-- A missing-information request only makes sense for a draft: when the admin publishes it anyway ("Publish now"),
-- archives it or it leaves draft in any other way, the open request is closed (completed when published).
-- Also: the agent's raw WhatsApp text (house numbers, phone numbers, internal notes such as "List.am only") is no
-- longer readable through the public listings view — the column stays for compatibility but is always null.
-- Rollback: re-create published_property_listings with p.description (20261128100000);
-- drop trigger properties_close_info_requests on public.properties; drop function public.close_info_requests_off_draft();
create or replace function public.close_info_requests_off_draft()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  if old.listing_status = 'draft' and new.listing_status <> 'draft' then
    update listing_info_requests
       set status = case when new.listing_status = 'published' then 'completed' else 'cancelled' end,
           completed_at = now()
     where property_id = new.id and status = 'open';
  end if;
  return new;
end;
$function$;

revoke all on function public.close_info_requests_off_draft() from public, anon, authenticated;

drop trigger if exists properties_close_info_requests on public.properties;
create trigger properties_close_info_requests
  after update of listing_status on public.properties
  for each row execute function public.close_info_requests_off_draft();

-- the one request left open by a manual publish before this migration
update public.listing_info_requests r
   set status = 'completed', completed_at = now()
  from public.properties p
 where p.id = r.property_id and r.status = 'open' and p.listing_status = 'published';

create or replace view public.published_property_listings
with (security_invoker = true) as
select p.id, p.slug, p.title, null::text as description, p.intent, p.property_type, p.country, p.city, p.district,
       p.price, p.currency, p.price_period, p.price_negotiable, p.area_sqm, p.land_area_sqm, p.rooms,
       p.bedrooms, p.bathrooms, p.floor, p.total_floors, p.year_built, p.features, p.featured,
       p.published_at, p.updated_at,
       cover.storage_path as primary_image_path,
       coalesce(gallery.images, '[]'::jsonb) as images,
       ag.name as agent_name, ag.phone as agent_phone, ag.whatsapp_phone as agent_whatsapp,
       p.living_area_sqm, p.ceiling_height_m, p.building_type, p.is_new_building, p.has_elevator, p.is_furnished,
       p.has_appliances, p.is_renovated, p.open_balconies, p.closed_balconies, p.has_garage, p.has_basement,
       p.has_storage_room,
       round(p.price * fx.amd_per_unit) as price_amd,
       round(p.price * fx.amd_per_unit / nullif(usd.amd_per_unit, 0)) as price_usd
  from properties p
  left join lateral (select i.storage_path from property_images i where i.property_id = p.id
                      order by i.is_primary desc, i.sort_order limit 1) cover on true
  left join lateral (select jsonb_agg(jsonb_build_object('id', i.id, 'storage_path', i.storage_path,
                                                         'sort_order', i.sort_order, 'alt_text', i.alt_text,
                                                         'is_primary', i.is_primary, 'width', i.width,
                                                         'height', i.height) order by i.sort_order) as images
                       from property_images i where i.property_id = p.id) gallery on true
  left join lateral (select a.name, a.phone, a.whatsapp_phone from agents a
                      where a.id = p.agent_id and a.is_active) ag on true
  left join currency_rates fx on fx.currency = p.currency
  left join currency_rates usd on usd.currency = 'USD'
 where p.listing_status = 'published';

-- anonymous readers can no longer select the text column directly either
revoke select (description) on public.properties from anon, authenticated;
