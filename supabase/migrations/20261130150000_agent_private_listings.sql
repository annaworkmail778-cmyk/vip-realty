-- "Կայքում պետք չի լինի" (the owner does not want the listing on the website): when the AI flags a publish
-- restriction, the listing is kept in the database and never published — no question to the agent or the admin.
-- It is set aside as a rejected draft with a clear note (Admin → Listings → "Draft · rejected"); the admin is told
-- and can still publish it with one button. Unclear instructions and status changes still go to the admin.
-- Rollback: re-apply automation_review_property from 20261128210000_reposts_flags_end_marker.sql.
do $$
declare
  d text;
  a1 text := $q$  v_missing := listing_missing_fields(p.id);
$q$;
  b1 text := $q$  -- the agent asked not to put it on the website: keep it in the database, unpublished
  if exists (select 1 from jsonb_array_elements(v_flags) f where f ->> 'type' = 'publish_restriction') then
    update properties
       set review_status = 'rejected', review_note = 'Կայքում չհրապարակել (գործակալի խնդրանքով)',
           reviewed_at = now(), reviewed_by = 'automation',
           metadata = jsonb_set(metadata, '{automation,private}', 'true'::jsonb)
     where id = p.id;
    update listing_info_requests set status = 'cancelled', completed_at = now() where property_id = p.id and status = 'open';
    perform property_event(p, 'property.kept_private', 'info', 'n8n', v_corr, jsonb_build_object('flags', v_flags));
    return jsonb_build_object('ok', true, 'outcome', 'kept_private', 'property_id', p.id, 'slug', p.slug,
                              'title', p.title, 'agent_name', g.name, 'agent_chat_id', g.telegram_chat_id,
                              'flags', (select jsonb_agg(f) from jsonb_array_elements(v_flags) f
                                         where f ->> 'type' = 'publish_restriction'));
  end if;

  v_missing := listing_missing_fields(p.id);
$q$;
  a2 text := $q$where f ->> 'type' in ('publish_restriction', 'status_change', 'unclear');$q$;
  b2 text := $q$where f ->> 'type' in ('status_change', 'unclear');$q$;
begin
  d := pg_get_functiondef('public.automation_review_property'::regproc);
  if position('property.kept_private' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a1, ''))) <> length(a1) or (length(d) - length(replace(d, a2, ''))) <> length(a2) then
    raise exception 'automation_review_property: expected text not found exactly once';
  end if;
  execute replace(replace(d, a1, b1), a2, b2);
end $$;
