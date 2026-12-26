-- A sign-in for the nightly backup (automation/ops/backup-supabase.sh): it can read every row and change nothing.
-- The password is set separately, as a SCRAM verifier, so neither it nor anything it can be recovered from is in Git.
-- Rollback:  revoke pg_read_all_data from backup_reader; drop role backup_reader;
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'backup_reader') then
    create role backup_reader login bypassrls connection limit 4;
  end if;
end $$;
grant pg_read_all_data to backup_reader;
alter role backup_reader set default_transaction_read_only = on;
alter role backup_reader set statement_timeout = '10min';
