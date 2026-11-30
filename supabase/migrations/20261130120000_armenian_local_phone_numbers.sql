-- Agent and agency phone numbers typed the Armenian way ("077 12 34 56", "77123456", "374 77 123456") are stored
-- in international form (+37477123456) instead of being refused by the +E.164 checks.
-- Rollback: re-create admin_normalize_phone from 20260919174322_agency_agent_management.sql.
create or replace function public.admin_normalize_phone(p_value text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  with v as (
    select regexp_replace(regexp_replace(btrim(p_value), '[\s().-]', '', 'g'), '^00', '+') as s
  )
  select case
    when p_value is null or btrim(p_value) = '' then null
    when s ~ '^0[1-9][0-9]{7}$' then '+374' || substr(s, 2)   -- 077123456
    when s ~ '^[1-9][0-9]{7}$' then '+374' || s               -- 77123456
    when s ~ '^374[0-9]{8}$' then '+' || s                     -- 37477123456
    else s
  end
  from v;
$function$;
