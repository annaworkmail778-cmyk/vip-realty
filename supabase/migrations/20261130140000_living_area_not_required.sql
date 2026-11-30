-- The agency asked (2026-11-30): living area is not a required fact. Agents give one area ("Մակերես՝ 90 քմ"),
-- which is stored as the total area. Living area is still read and shown when an agent writes it.
-- Rollback: re-apply listing_required_fields from 20261128100000_required_fields_auto_publish.sql.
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
        array['district', 'area_sqm', 'rooms', 'floor', 'total_floors', 'ceiling_height_m',
              'is_new_building', 'building_type', 'has_elevator', 'is_furnished', 'has_appliances', 'is_renovated',
              'balconies', 'garage_basement_storage']
      when p_property_type in ('house', 'villa', 'townhouse') then
        array['district', 'area_sqm', 'land_area_sqm', 'rooms', 'total_floors', 'ceiling_height_m', 'building_type',
              'is_furnished', 'has_appliances', 'is_renovated', 'garage_basement_storage']
      when p_property_type in ('commercial', 'office', 'retail', 'warehouse') then
        array['district', 'area_sqm', 'floor', 'is_renovated']
      when p_property_type = 'land' then
        array['district', 'land_area_sqm']
      else
        array['district', 'area_sqm']
    end);
$function$;

-- open requests no longer list it
update public.listing_info_requests r set missing_fields = public.listing_missing_fields(r.property_id)
 where r.status = 'open';
