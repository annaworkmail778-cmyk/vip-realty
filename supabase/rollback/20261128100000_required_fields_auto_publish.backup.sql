-- Run BEFORE 20261128100000_required_fields_auto_publish.sql: saves what the migration replaces, for the rollback.
insert into public._vip_demo_function_backup (function_name, function_def)
select 'rf2026-11-28:fn:' || p.proname, pg_get_functiondef(p.oid)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('properties_listing_lifecycle', 'admin_set_listing_status', 'validate_property_extraction_structure',
                     'property_publication_check', 'record_extraction_result', 'generate_pending_property_drafts',
                     'generate_property_draft', 'admin_update_property', 'demo_photos_to_attach');
insert into public._vip_demo_function_backup (function_name, function_def)
select 'rf2026-11-28:view:' || c.relname, 'create view public.' || c.relname || ' as ' || pg_get_viewdef(c.oid)
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relname in ('published_property_listings', 'admin_property_review', 'admin_agents');
select function_name from public._vip_demo_function_backup where function_name like 'rf2026-11-28:%' order by 1;
