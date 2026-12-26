#!/bin/bash
# Nightly copy of the Supabase database and listing photos onto the server (the free plan keeps no backups).
#
#   backup-supabase.sh          make the copy
#   backup-supabase.sh verify   restore the newest copy into a throwaway database and count its rows
#
# Signs in as `backup_reader`, which can read everything and change nothing. Its password is only in .env.backup
# (mode 600, not in Git). Keeps 30 days of the database; photos are only ever added, each stored once.
# A failure, and once a week a success, is reported to the admin's Telegram through the n8n health workflow.
set -euo pipefail; umask 077
cd "${BACKUP_ROOT:-/srv/vip-realty}"
set -a; . ./.env.backup; set +a        # PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSSLMODE SUPABASE_URL HEALTH_TOKEN
OUT=backups-supabase; IMAGE=postgres:17-alpine; WARN_MB=800
mkdir -p "$OUT/photos"

pg() { # a PostgreSQL client of the database's own version; the password travels in the environment, not in argv
  if [ -n "${PG_LOCAL:-}" ]; then "$@"; else
    docker run --rm -i --network host -e PGHOST -e PGPORT -e PGUSER -e PGPASSWORD -e PGDATABASE -e PGSSLMODE "$IMAGE" "$@"
  fi
}
notify() { # $1 text
  [ -n "${HEALTH_URL:-}" ] || { echo "notify: $1"; return 0; }
  python3 -c 'import json,sys; print(json.dumps({"kind":"backup","text":sys.argv[1]}))' "$1" |
    curl -fsS -m 20 -H "x-vip-health-token: $HEALTH_TOKEN" -H 'content-type: application/json' -d @- "$HEALTH_URL" >/dev/null || echo "notify failed"
}

if [ "${1:-}" = verify ]; then
  F=$(ls "$OUT"/db-*.dump | tail -1); echo "checking $F"
  C=vip-backup-verify; trap 'docker stop $C >/dev/null 2>&1' EXIT
  docker run -d --rm --name $C --network none -e POSTGRES_HOST_AUTH_METHOD=trust "$IMAGE" >/dev/null
  for _ in $(seq 30); do docker exec $C pg_isready -q -h 127.0.0.1 -U postgres && break; sleep 1; done
  # Supabase's own roles and extensions do not exist here, so only the tables and their rows are restored.
  docker exec -i $C psql -qU postgres -c 'create schema if not exists extensions' </dev/null
  docker exec -i $C pg_restore -U postgres -d postgres --no-owner --no-acl --section=pre-data --section=data < "$F" 2>"$OUT/verify.log" || true
  docker exec -i $C psql -qAtU postgres -c "select schemaname||'.'||tablename||' '||(xpath('/row/c/text()',query_to_xml(format('select count(*) c from %I.%I',schemaname,tablename),false,true,'')))[1]::text from pg_tables where schemaname in ('public','storage') order by 1" </dev/null
  exit
fi

STEP=start
exec 3>&1   # the trap may run while a command's output is redirected into a file
trap 'c=$?; exec 1>&3; [ $c = 0 ] || { echo "$(date +%FT%T%z) FAILED at $STEP"; notify "🔴 Պահուստային պատճենը չստացվեց ($STEP)։ Ասեք ծրագրավորողին։"; }' EXIT
if command -v flock >/dev/null; then exec 9>"$OUT/.lock"; flock -n 9 || { echo "already running"; exit 0; }; fi

STEP=database
DAY=$(date +%F)
pg pg_dump -Fc --schema=public --schema=storage --schema=supabase_migrations > "$OUT/db.tmp" </dev/null
pg pg_restore -l < "$OUT/db.tmp" > "$OUT/contents.tmp"
grep -q "TABLE DATA public properties" "$OUT/contents.tmp"
LIVE=$(pg psql -qAtc "select count(*) from public.properties" </dev/null)
[ "$LIVE" -gt 0 ]
mv "$OUT/db.tmp" "$OUT/db-$DAY.dump"

STEP=photos
pg psql -qAtc "select json_build_object('b',o.bucket_id,'n',o.name,'s',(o.metadata->>'size')::bigint,'p',b.public) from storage.objects o join storage.buckets b on b.id=o.bucket_id where o.metadata is not null" </dev/null > "$OUT/objects.tmp"
REPORT=$(python3 - "$OUT" <<'PY'
import concurrent.futures as cf, json, os, sys, urllib.parse, urllib.request
out = sys.argv[1]; root = os.path.realpath(os.path.join(out, "photos")); base = os.environ["SUPABASE_URL"]
rows = [json.loads(l) for l in open(os.path.join(out, "objects.tmp")) if l.strip()]
def get(o):
    path = os.path.realpath(os.path.join(root, o["b"], o["n"]))
    if not path.startswith(root + os.sep): return "bad"
    if os.path.exists(path) and os.path.getsize(path) == o["s"]: return "have"
    if not o["p"]: return "private"
    url = f"{base}/storage/v1/object/public/{urllib.parse.quote(o['b'])}/{urllib.parse.quote(o['n'])}"
    for attempt in range(3):
        try:
            data = urllib.request.urlopen(url, timeout=30).read()
            if len(data) == o["s"]:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path + ".part", "wb") as f: f.write(data)
                os.replace(path + ".part", path); return "new"
        except Exception: pass
    return "failed"
with cf.ThreadPoolExecutor(6) as ex: res = list(ex.map(get, rows))
bad = [r for r in res if r in ("bad", "private", "failed")]
print(len(rows), res.count("new"), len(bad), round(sum(o["s"] for o in rows) / 1e6))
PY
)
read -r TOTAL NEW BAD MB <<< "$REPORT"
echo "$(date +%FT%T%z) photos: $TOTAL total, $NEW new, $BAD not copied, $MB MB"
[ "$BAD" = 0 ]

STEP=cleanup
find "$OUT" -maxdepth 1 -name 'db-*.dump' -mtime +30 -delete
SIZE=$(du -sh "$OUT" | cut -f1)
echo "$(date +%FT%T%z) ok: $LIVE listings, $TOTAL photos, $SIZE"
if [ "$MB" -ge "$WARN_MB" ]; then notify "⚠️ Լուսանկարները $MB ՄԲ են, Supabase-ի անվճար սահմանը 1000 ՄԲ է։"; fi
if [ "$(date +%u)" = 7 ] || [ -n "${NOTIFY_OK:-}" ]; then notify "💾 Պահուստային պատճենը կարգին է՝ $LIVE հայտարարություն, $TOTAL լուսանկար ($SIZE)։"; fi
