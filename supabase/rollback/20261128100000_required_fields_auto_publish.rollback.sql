-- Rollback of 20261128100000_required_fields_auto_publish.sql.
-- Uses the definitions saved by the pre-migration snapshot (backup step) in public._vip_demo_function_backup
-- under function_name 'rf2026-11-28:<name>'. Run as one transaction.
begin;

-- paused listings go back on the website first (the old status check has no 'paused')
update public.properties set listing_status = 'published' where listing_status = 'paused';

-- functions and views that existed before: their saved definitions
do $$
declare r record;
begin
  for r in select function_name, function_def from public._vip_demo_function_backup
            where function_name like 'rf2026-11-28:fn:%' order by function_name loop
    execute r.function_def;
  end loop;
end $$;

drop view if exists public.published_property_listings;
drop view if exists public.admin_property_review;
drop view if exists public.admin_agents;
do $$
declare r record;
begin
  for r in select function_name, function_def from public._vip_demo_function_backup
            where function_name like 'rf2026-11-28:view:%' order by function_name loop
    execute r.function_def;
  end loop;
end $$;
alter view public.published_property_listings set (security_invoker = true);
alter view public.admin_property_review set (security_invoker = true);
alter view public.admin_agents set (security_invoker = true);
grant select on public.published_property_listings to anon, authenticated;

-- objects that are new in the migration
drop function if exists public.set_currency_rates(jsonb, text);
drop function if exists public.listing_required_fields(uuid, text);
drop function if exists public.listing_missing_fields(uuid);
drop function if exists public.listing_field_labels_hy(text[]);
drop function if exists public.extraction_draftable(jsonb);
drop function if exists public.property_facts_from_features(jsonb);
drop function if exists public.automation_review_property(uuid, text);
drop function if exists public.listing_info_request_sent(uuid, bigint, bigint, boolean);
drop function if exists public.telegram_link_agent(text, bigint, text);
drop function if exists public.telegram_set_agency_group(bigint);
drop function if exists public.listing_info_reply(bigint, bigint, text, text);
drop function if exists public.apply_listing_info_extraction(uuid, uuid, text, text, text, text);
drop view if exists public.public_currency_rates;
drop table if exists public.listing_info_requests;
drop table if exists public.currency_rates;

alter table public.properties drop constraint properties_listing_status_check;
alter table public.properties add constraint properties_listing_status_check
  check (listing_status in ('draft', 'published', 'sold', 'rented', 'archived'));

alter table public.agents
  drop column if exists telegram_chat_id, drop column if exists telegram_username,
  drop column if exists telegram_linked_at, drop column if exists telegram_link_code;
alter table public.properties
  drop column if exists living_area_sqm, drop column if exists ceiling_height_m, drop column if exists building_type,
  drop column if exists is_new_building, drop column if exists has_elevator, drop column if exists is_furnished,
  drop column if exists has_appliances, drop column if exists is_renovated, drop column if exists open_balconies,
  drop column if exists closed_balconies, drop column if exists has_garage, drop column if exists has_basement,
  drop column if exists has_storage_room;

commit;
