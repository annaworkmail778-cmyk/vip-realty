-- The agency asked (2026-12-19): ceiling height and garage/basement/storage are no longer required facts.
-- Agents almost never write them, so they only produced extra questions. They are still read and shown
-- when an agent writes them.
-- Rollback: re-apply listing_required_fields from 20261130140000_living_area_not_required.sql, then
-- recompute open requests the same way (closed requests stay closed).
create or replace function public.listing_required_fields(p_agency_id uuid, p_property_type text)
returns text[]
language sql
stable
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce(
    (select array(select jsonb_array_elements_text(a.settings -> 'listing_required_fields' -> p_property_type))
       from agencies a
      where a.id = p_agency_id
        and jsonb_typeof(a.settings -> 'listing_required_fields' -> p_property_type) = 'array'),
    case
      when p_property_type in ('apartment', 'penthouse') then
        array['district', 'area_sqm', 'rooms', 'floor', 'total_floors',
              'is_new_building', 'building_type', 'has_elevator', 'is_furnished', 'has_appliances', 'is_renovated',
              'balconies']
      when p_property_type in ('house', 'villa', 'townhouse') then
        array['district', 'area_sqm', 'land_area_sqm', 'rooms', 'total_floors', 'building_type',
              'is_furnished', 'has_appliances', 'is_renovated']
      when p_property_type in ('commercial', 'office', 'retail', 'warehouse') then
        array['district', 'area_sqm', 'floor', 'is_renovated']
      when p_property_type = 'land' then
        array['district', 'land_area_sqm']
      else
        array['district', 'area_sqm']
    end);
$function$;

-- open requests no longer list them
update public.listing_info_requests r set missing_fields = public.listing_missing_fields(r.property_id)
 where r.status = 'open';

-- a live listing whose request now has nothing missing is complete
update public.listing_info_requests r set status = 'completed', completed_at = now()
  from public.properties p
 where p.id = r.property_id
   and r.status = 'open'
   and p.listing_status in ('published', 'paused')
   and coalesce(cardinality(r.missing_fields), 0) = 0;
