-- Photos sent in the same second got the same base sort_order. demo_record_photo runs once per photo, in
-- parallel; two calls could both see a free slot and one insert then failed on the unique (property_id,
-- sort_order) index. The failed photos stayed leased and were only added by the late-photo sweep five minutes
-- later (seen 2026-11-26: 3 of 5 photos on the card, 2 added after ~5 min).
-- Fix: serialise per property with a transaction advisory lock, so every photo of a burst is attached on the
-- first pass. Behaviour is otherwise unchanged.
create or replace function public.demo_record_photo(p_media_id uuid, p_property_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  wm      whatsapp_media%rowtype;
  m       whatsapp_messages%rowtype;
  p       properties%rowtype;
  v_path  text;
  v_sort  integer;
begin
  perform pg_advisory_xact_lock(hashtext('vip_demo_record_photo:' || p_property_id::text));

  select * into wm from whatsapp_media where id = p_media_id for update;
  if wm.id is null or wm.status_reason <> 'demo_attaching' or wm.target_property_id is distinct from p_property_id then
    return jsonb_build_object('ok', false, 'reason', 'not_leased');
  end if;
  select * into m from whatsapp_messages where id = wm.message_id;
  select * into p from properties where id = p_property_id;
  if p.id is null then
    return jsonb_build_object('ok', false, 'reason', 'property_missing');
  end if;

  v_path := 'properties/' || p.id || '/' || wm.id || '.' || public.demo_media_ext(wm.mime_type);
  if not exists (select 1 from storage.objects o where o.bucket_id = 'property-images' and o.name = v_path) then
    update whatsapp_media set status_reason = 'demo_inbox', updated_at = now() where id = wm.id;
    return jsonb_build_object('ok', false, 'reason', 'file_not_moved');
  end if;

  if not exists (select 1 from property_images where storage_path = v_path) then
    v_sort := greatest(0, (extract(epoch from coalesce(m.provider_timestamp, m.received_at)) - 1767225600)::integer) * 20;
    while exists (select 1 from property_images where property_id = p.id and sort_order = v_sort) loop
      v_sort := v_sort + 1;
    end loop;
    insert into property_images (agency_id, property_id, media_id, storage_path, sort_order, is_primary, width, height)
    values (p.agency_id, p.id, null, v_path, v_sort, false, wm.width, wm.height);
  end if;

  update whatsapp_messages set session_id = p.created_from_session_id, agent_id = coalesce(agent_id, p.agent_id)
   where id = m.id and session_id is null;
  update whatsapp_media set download_status = 'skipped', status_reason = 'demo_attached_directly', updated_at = now()
   where id = wm.id;

  return jsonb_build_object('ok', true, 'property_id', p.id, 'storage_path', v_path);
end;
$function$;
