-- =============================================================================
-- Required listing fields, automatic publishing, "missing information" requests to the agent,
-- a paused listing state and AMD/USD prices (requested by VIP Realty on 2026-11-28).
--
-- 1. Thirteen new property facts (columns), extracted by the AI and editable in the admin:
--      living_area_sqm, ceiling_height_m, building_type (stone|panel|monolith|brick|wood|other),
--      is_new_building, has_elevator, is_furnished, has_appliances, is_renovated,
--      open_balconies, closed_balconies, has_garage, has_basement, has_storage_room.
--    area_sqm stays the TOTAL area. The extraction schema accepts the new fields as optional, so the
--    old prompt keeps working until the n8n prompt is switched (property-extraction-v2).
-- 2. listing_missing_fields(property): the required facts that are still unknown, per property type
--    (defaults below; an agency may override them in agencies.settings -> 'listing_required_fields').
--    A building of 5 floors or fewer needs no elevator answer. Unresolved conflicts count as missing.
-- 3. automation_review_property(property): a complete WhatsApp draft is approved and published by
--    'automation' with no admin step; an incomplete one gets an open listing_info_requests row that n8n
--    sends to the agent (Telegram DM when the agent linked Telegram, the agency Telegram group when one
--    is configured, otherwise the admin chat). The agent (or the admin) replies to that message; the
--    reply is re-read by the AI together with the original messages (listing_info_reply ->
--    apply_listing_info_extraction) and the listing is published as soon as nothing is missing.
--    Drafts are now also created from incomplete or conflicting extractions that carry a minimum of
--    listing facts, so the agent can be asked for the rest; city defaults to Yerevan.
-- 4. listing_status 'paused': hidden from the website, kept in the database, resumable.
--    published -> paused -> published | archived | sold | rented | draft.
-- 5. currency_rates (AMD per unit, from the Central Bank of Armenia) and price_amd / price_usd in the
--    public listings view, so every price is shown in dram and dollars and price filters work across
--    currencies. set_currency_rates() is called daily by n8n.
--
-- Rollback (in this order): restore the previous definitions of the replaced functions and views from
-- supabase/migrations (generate_property_draft, generate_pending_property_drafts, record_extraction_result,
-- validate_property_extraction_structure, property_publication_check, admin_update_property,
-- admin_set_listing_status, properties_listing_lifecycle, demo_photos_to_attach, admin_property_review,
-- published_property_listings, admin_agents); update properties set listing_status = 'published' where
-- listing_status = 'paused'; restore properties_listing_status_check; drop the new functions, tables
-- (listing_info_requests, currency_rates), the public_currency_rates view and the new columns.
-- =============================================================================

-- ------------------------------------------------------------------ 1. new facts
alter table public.properties
  add column if not exists living_area_sqm   numeric,
  add column if not exists ceiling_height_m  numeric(4,2),
  add column if not exists building_type     text,
  add column if not exists is_new_building   boolean,
  add column if not exists has_elevator      boolean,
  add column if not exists is_furnished      boolean,
  add column if not exists has_appliances    boolean,
  add column if not exists is_renovated      boolean,
  add column if not exists open_balconies    smallint,
  add column if not exists closed_balconies  smallint,
  add column if not exists has_garage        boolean,
  add column if not exists has_basement      boolean,
  add column if not exists has_storage_room  boolean;

alter table public.properties
  add constraint properties_living_area_sqm_check check (living_area_sqm > 0 and living_area_sqm < 100000),
  add constraint properties_ceiling_height_m_check check (ceiling_height_m between 1.8 and 10),
  add constraint properties_building_type_check
    check (building_type in ('stone', 'panel', 'monolith', 'brick', 'wood', 'other')),
  add constraint properties_open_balconies_check check (open_balconies between 0 and 20),
  add constraint properties_closed_balconies_check check (closed_balconies between 0 and 20);

grant select (living_area_sqm, ceiling_height_m, building_type, is_new_building, has_elevator, is_furnished,
              has_appliances, is_renovated, open_balconies, closed_balconies, has_garage, has_basement,
              has_storage_room)
  on public.properties to anon, authenticated;

-- ------------------------------------------------------------------ 4. paused
alter table public.properties drop constraint properties_listing_status_check;
alter table public.properties add constraint properties_listing_status_check
  check (listing_status in ('draft', 'published', 'paused', 'sold', 'rented', 'archived'));

create or replace function public.properties_listing_lifecycle()
returns trigger
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
begin
  if tg_op = 'INSERT' then
    new.listing_status_changed_at := now();
    if new.listing_status = 'published' then
      new.published_at := coalesce(new.published_at, now());
    end if;
    return new;
  end if;

  if new.listing_status is distinct from old.listing_status then
    if not (
         (old.listing_status = 'draft'     and new.listing_status in ('published', 'archived'))
      or (old.listing_status = 'published' and new.listing_status in ('draft', 'paused', 'sold', 'rented', 'archived'))
      or (old.listing_status = 'paused'    and new.listing_status in ('published', 'draft', 'sold', 'rented', 'archived'))
      or (old.listing_status = 'sold'      and new.listing_status in ('published', 'archived'))
      or (old.listing_status = 'rented'    and new.listing_status in ('published', 'archived'))
      or (old.listing_status = 'archived'  and new.listing_status = 'draft')
    ) then
      raise exception 'invalid listing_status transition: % -> %', old.listing_status, new.listing_status
        using errcode = 'check_violation';
    end if;

    new.listing_status_changed_at := now();
    -- a resumed listing keeps its original publication date
    if new.listing_status = 'published' and old.listing_status <> 'paused' then
      new.published_at := now();
    end if;
  end if;

  return new;
end;
$function$;

create or replace function public.admin_set_listing_status(p_property_id uuid, p_target text, p_expected_version integer,
                                                           p_actor text default null::text, p_reason text default null::text)
returns jsonb
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
declare
  p        properties%rowtype;
  v_actor  text := admin_actor(p_actor);
  v_reason text := left(nullif(btrim(regexp_replace(coalesce(p_reason, ''), '[[:cntrl:]]', ' ', 'g')), ''), 500);
  v_from   text;
  v_ok     boolean;
begin
  if p_target not in ('sold', 'rented', 'archived', 'draft', 'paused', 'published') then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_request', 'reason', 'invalid_target');
  end if;
  select * into p from properties where id = p_property_id for update;
  if p.id is null then
    return jsonb_build_object('ok', false, 'outcome', 'not_found');
  end if;
  if p.agency_id is null then
    return jsonb_build_object('ok', false, 'outcome', 'not_reviewable', 'reason', 'no_agency');
  end if;
  if p.listing_status = p_target then
    return jsonb_build_object('ok', true, 'outcome', 'already', 'listing_status', p.listing_status,
                              'state_version', p.state_version);
  end if;
  if p_expected_version is distinct from p.state_version then
    return jsonb_build_object('ok', false, 'outcome', 'stale', 'listing_status', p.listing_status,
                              'state_version', p.state_version);
  end if;

  v_ok := case p_target
            when 'sold'      then p.listing_status in ('published', 'paused') and p.intent = 'buy'
            when 'rented'    then p.listing_status in ('published', 'paused') and p.intent = 'rent'
            when 'archived'  then p.listing_status in ('draft', 'published', 'paused', 'sold', 'rented')
            when 'draft'     then p.listing_status in ('published', 'paused', 'archived')
            when 'paused'    then p.listing_status = 'published'
            -- resuming only; a draft is published through admin_publish_property
            when 'published' then p.listing_status = 'paused'
          end;
  if not v_ok then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_transition', 'listing_status', p.listing_status,
                              'intent', p.intent);
  end if;

  v_from := p.listing_status;
  begin
    update properties set listing_status = p_target where id = p.id returning * into p;
  exception when check_violation then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_transition', 'listing_status', v_from);
  end;
  perform property_event(p, 'property.status_changed', 'info', 'admin', null,
    jsonb_build_object('actor_kind', 'admin', 'actor', v_actor, 'from', v_from, 'to', p_target, 'reason', v_reason));
  return jsonb_build_object('ok', true, 'outcome', 'changed', 'from', v_from, 'listing_status', p.listing_status,
                            'state_version', p.state_version, 'slug', p.slug);
end;
$function$;

-- ------------------------------------------------------------------ 5. currency rates
create table if not exists public.currency_rates (
  currency     text primary key check (currency in ('AMD', 'USD', 'EUR', 'RUB')),
  amd_per_unit numeric not null check (amd_per_unit > 0 and amd_per_unit < 100000),
  source       text not null default 'manual' check (char_length(source) <= 60),
  updated_at   timestamptz not null default now()
);
alter table public.currency_rates enable row level security;
revoke all on table public.currency_rates from anon, authenticated;
grant select on table public.currency_rates to anon, authenticated;
create policy currency_rates_public_read on public.currency_rates for select to anon, authenticated using (true);

-- Central Bank of Armenia, 2026-11-27
insert into public.currency_rates (currency, amd_per_unit, source) values
  ('AMD', 1, 'fixed'), ('USD', 360.12, 'cba.am'), ('EUR', 394.84, 'cba.am'), ('RUB', 4.383, 'cba.am')
on conflict (currency) do nothing;

create or replace function public.set_currency_rates(p_rates jsonb, p_source text default 'cba.am')
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_code text;
  v_rate numeric;
  v_n    integer := 0;
begin
  if p_rates is null or jsonb_typeof(p_rates) <> 'object' then
    return jsonb_build_object('ok', false, 'reason', 'rates_not_object');
  end if;
  foreach v_code in array array['USD', 'EUR', 'RUB'] loop
    begin
      v_rate := nullif(btrim(p_rates ->> v_code), '')::numeric;
    exception when others then
      v_rate := null;
    end;
    -- a sanity band: one bad response must never reprice the website
    continue when v_rate is null
               or v_rate <= 0
               or abs(v_rate - (select amd_per_unit from currency_rates where currency = v_code))
                  > 0.25 * (select amd_per_unit from currency_rates where currency = v_code);
    update currency_rates set amd_per_unit = round(v_rate, 4), source = left(coalesce(p_source, 'n8n'), 60),
                              updated_at = now()
     where currency = v_code;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'updated', v_n,
                            'rates', (select jsonb_object_agg(currency, amd_per_unit) from currency_rates));
end;
$function$;

create or replace view public.public_currency_rates
with (security_invoker = true) as
select currency, amd_per_unit, updated_at from public.currency_rates;
grant select on public.public_currency_rates to anon, authenticated;

-- ------------------------------------------------------------------ Telegram: agents and requests
alter table public.agents
  add column if not exists telegram_chat_id   bigint,
  add column if not exists telegram_username  text,
  add column if not exists telegram_linked_at timestamptz,
  add column if not exists telegram_link_code text;

alter table public.agents
  add constraint agents_telegram_username_check check (telegram_username ~ '^[A-Za-z0-9_]{1,64}$'),
  add constraint agents_telegram_link_code_check check (telegram_link_code ~ '^[a-z0-9]{12,40}$');
create unique index if not exists agents_telegram_chat_id_key on public.agents (telegram_chat_id)
  where telegram_chat_id is not null;
create unique index if not exists agents_telegram_link_code_key on public.agents (telegram_link_code)
  where telegram_link_code is not null;
update public.agents set telegram_link_code = substr(md5(gen_random_uuid()::text || id::text), 1, 20)
 where telegram_link_code is null;
alter table public.agents alter column telegram_link_code set default substr(md5(gen_random_uuid()::text), 1, 20);

create table if not exists public.listing_info_requests (
  id              uuid primary key default gen_random_uuid(),
  agency_id       uuid not null references public.agencies (id) on delete cascade,
  property_id     uuid not null references public.properties (id) on delete cascade,
  agent_id        uuid references public.agents (id) on delete set null,
  status          text not null default 'open' check (status in ('open', 'completed', 'cancelled')),
  missing_fields  text[] not null default '{}',
  target          text not null default 'admin' check (target in ('agent_dm', 'agent_group', 'admin')),
  chat_id         bigint,
  message_id      bigint,
  admin_message_id bigint,
  replies         jsonb not null default '[]'::jsonb check (jsonb_typeof(replies) = 'array'),
  attempt_id      uuid,
  extraction_input jsonb,
  last_raw_output text check (char_length(last_raw_output) <= 200000),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  completed_at    timestamptz
);
create unique index if not exists listing_info_requests_one_open on public.listing_info_requests (property_id)
  where status = 'open';
create index if not exists listing_info_requests_message on public.listing_info_requests (chat_id, message_id);
create index if not exists listing_info_requests_admin_message on public.listing_info_requests (admin_message_id);
alter table public.listing_info_requests enable row level security;
revoke all on table public.listing_info_requests from anon, authenticated;
create trigger listing_info_requests_touch before update on public.listing_info_requests
  for each row execute function public.touch_updated_at();

-- ------------------------------------------------------------------ extraction schema: optional new fields
create or replace function public.validate_property_extraction_structure(p_output jsonb, p_input jsonb)
returns jsonb
language plpgsql
stable
set search_path to 'public', 'pg_temp'
as $function$
declare
  c_fields   constant text[] := array['title', 'description', 'intent', 'property_type', 'country', 'city',
                                      'district', 'address', 'latitude', 'longitude', 'price', 'currency',
                                      'price_negotiable', 'price_period', 'area_sqm', 'land_area_sqm', 'rooms',
                                      'bedrooms', 'bathrooms', 'floor', 'total_floors', 'year_built', 'features'];
  -- property-extraction-v2 fields; absent in v1 output, which is accepted as "unknown"
  c_optional constant text[] := array['living_area_sqm', 'ceiling_height_m', 'building_type', 'is_new_building',
                                      'has_elevator', 'is_furnished', 'has_appliances', 'is_renovated',
                                      'open_balconies', 'closed_balconies', 'has_garage', 'has_basement',
                                      'has_storage_room'];
  c_booleans constant text[] := array['price_negotiable', 'is_new_building', 'has_elevator', 'is_furnished',
                                      'has_appliances', 'is_renovated', 'has_garage', 'has_basement',
                                      'has_storage_room'];
  c_critical constant text[] := array['intent', 'property_type', 'city', 'price', 'currency'];
  c_statuses constant text[] := array['explicit', 'normalized', 'uncertain', 'conflicting', 'unknown'];
  c_types    constant text[] := array['apartment', 'penthouse', 'house', 'villa', 'townhouse', 'commercial', 'office',
                                      'retail', 'warehouse', 'land', 'garage', 'other'];
  v_all        text[] := c_fields || c_optional;
  v_issues     jsonb := '[]'::jsonb;
  v_fields     jsonb;
  v_msgs       jsonb := coalesce(p_input -> 'messages', '[]'::jsonb);
  v_max_seq    integer;
  v_name       text;
  v_key        text;
  v_entry      jsonb;
  v_value      jsonb;
  v_status     text;
  v_src        jsonb;
  v_seq        jsonb;
  v_n          integer;
  v_src_text   text;
  v_src_ok     boolean;
  v_evidence   text;
  v_text       text;
  v_num        numeric;
  v_ok         boolean;
  v_property   jsonb := '{}'::jsonb;
  v_statuses   jsonb := '{}'::jsonb;
  v_conflicts  jsonb;
  v_conflict   jsonb;
  v_conflicted text[] := '{}';
  v_unresolved boolean := false;
  v_incomplete boolean := false;
  v_result     text;
begin
  v_max_seq := jsonb_array_length(v_msgs);

  if p_output is null or jsonb_typeof(p_output) <> 'object' or jsonb_typeof(p_output -> 'fields') <> 'object' then
    return jsonb_build_object('status', 'invalid', 'property', '{}'::jsonb, 'statuses', '{}'::jsonb,
                              'issues', jsonb_build_array(extraction_issue('error', 'invalid_structure', null,
                                                          'output must be an object with a "fields" object')));
  end if;
  v_fields := p_output -> 'fields';

  for v_key in select jsonb_object_keys(p_output) loop
    if v_key not in ('fields', 'conflicts', 'notes', 'languages') then
      v_issues := v_issues || extraction_issue('error', 'unexpected_key', left(v_key, 60), 'unexpected top-level key');
    end if;
  end loop;

  for v_key in select jsonb_object_keys(v_fields) loop
    if v_key <> all (v_all) then
      v_issues := v_issues || extraction_issue('error', 'unexpected_field', left(v_key, 60), 'field is not in the extraction schema');
    end if;
  end loop;

  foreach v_name in array v_all loop
    v_entry := v_fields -> v_name;

    if v_entry is null then
      continue when v_name = any (c_optional);
      v_issues := v_issues || extraction_issue('error', 'missing_field', v_name, 'every schema field must be present');
      continue;
    end if;
    if jsonb_typeof(v_entry) <> 'object' then
      v_issues := v_issues || extraction_issue('error', 'invalid_field_entry', v_name, 'field entry must be an object');
      continue;
    end if;

    v_ok := true;
    for v_key in select jsonb_object_keys(v_entry) loop
      if v_key not in ('value', 'status', 'source_messages', 'evidence') then
        v_issues := v_issues || extraction_issue('error', 'unexpected_key', v_name, 'unexpected key ' || left(v_key, 40));
        v_ok := false;
      end if;
    end loop;
    if not (v_entry ? 'value' and v_entry ? 'status' and v_entry ? 'source_messages' and v_entry ? 'evidence') then
      v_issues := v_issues || extraction_issue('error', 'missing_key', v_name,
                                               'value, status, source_messages and evidence are required');
      continue;
    end if;
    continue when not v_ok;

    v_status := v_entry ->> 'status';
    v_value  := v_entry -> 'value';
    if v_status is null or v_status <> all (c_statuses) then
      v_issues := v_issues || extraction_issue('error', 'invalid_status', v_name,
                                               'status must be explicit|normalized|uncertain|conflicting|unknown');
      continue;
    end if;
    v_statuses := v_statuses || jsonb_build_object(v_name, v_status);

    if v_status in ('unknown', 'conflicting') and jsonb_typeof(v_value) <> 'null' then
      v_issues := v_issues || extraction_issue('error', 'value_must_be_null', v_name,
                                               v_status || ' fields must have a null value');
      continue;
    end if;
    if v_status in ('explicit', 'normalized', 'uncertain') and jsonb_typeof(v_value) = 'null' then
      v_issues := v_issues || extraction_issue('error', 'value_required', v_name,
                                               v_status || ' fields must have a value (use unknown for null)');
      continue;
    end if;

    -- source messages must exist in the input
    v_src := v_entry -> 'source_messages';
    if jsonb_typeof(v_src) <> 'array' then
      v_issues := v_issues || extraction_issue('error', 'invalid_source_messages', v_name, 'source_messages must be an array');
      continue;
    end if;
    v_src_text := '';
    v_src_ok := true;
    for v_seq in select e from jsonb_array_elements(v_src) e loop
      if jsonb_typeof(v_seq) <> 'number' or (v_seq #>> '{}')::numeric <> trunc((v_seq #>> '{}')::numeric)
         or (v_seq #>> '{}')::numeric < 1 or (v_seq #>> '{}')::numeric > v_max_seq then
        v_src_ok := false;
      else
        v_n := (v_seq #>> '{}')::integer;
        v_src_text := v_src_text || ' ' || coalesce(v_msgs -> (v_n - 1) ->> 'text', '') || ' ' ||
                      coalesce((select string_agg(x ->> 'filename', ' ')
                                  from jsonb_array_elements(coalesce(v_msgs -> (v_n - 1) -> 'media', '[]'::jsonb)) x), '');
      end if;
    end loop;
    if not v_src_ok then
      v_issues := v_issues || extraction_issue('error', 'invalid_source_messages', v_name,
                                               'source_messages must reference existing message seq numbers');
      continue;
    end if;

    continue when jsonb_typeof(v_value) = 'null';

    -- anti-hallucination: every non-null value must be backed by a verbatim quote from its source messages
    -- (only a composed title may omit evidence)
    if not (v_name = 'title' and v_status = 'normalized') then
      v_evidence := case when jsonb_typeof(v_entry -> 'evidence') = 'string' then v_entry ->> 'evidence' end;
      if jsonb_array_length(v_src) = 0 then
        v_issues := v_issues || extraction_issue('error', 'source_required', v_name, 'a value needs at least one source message');
        continue;
      elsif extraction_evidence_text(v_evidence) = ''
         or position(extraction_evidence_text(v_evidence) in extraction_evidence_text(v_src_text)) = 0 then
        v_issues := v_issues || extraction_issue('error', 'evidence_not_found', v_name,
                                                 'evidence is not a verbatim quote from the cited messages');
        continue;
      end if;
    end if;

    -- types and ranges (mirrors the properties constraints)
    v_ok := true;
    v_text := case when jsonb_typeof(v_value) = 'string' then v_value #>> '{}' end;
    v_num  := case when jsonb_typeof(v_value) = 'number' then (v_value #>> '{}')::numeric end;
    if v_name = any (c_booleans) then
      v_ok := jsonb_typeof(v_value) = 'boolean';
    else
      case v_name
        when 'title'            then v_ok := char_length(btrim(v_text)) between 3 and 160;
        when 'description'      then v_ok := char_length(btrim(v_text)) between 1 and 5000;
        when 'city'             then v_ok := char_length(btrim(v_text)) between 1 and 120;
        when 'district'         then v_ok := char_length(btrim(v_text)) between 1 and 120;
        when 'address'          then v_ok := char_length(btrim(v_text)) between 1 and 300;
        when 'intent'           then v_ok := v_text in ('buy', 'rent');
        when 'property_type'    then v_ok := v_text = any (c_types);
        when 'country'          then v_ok := v_text ~ '^[A-Z]{2}$';
        when 'currency'         then v_ok := v_text in ('USD', 'AMD', 'EUR', 'RUB');
        when 'price_period'     then v_ok := v_text in ('month', 'day', 'year');
        when 'building_type'    then v_ok := v_text in ('stone', 'panel', 'monolith', 'brick', 'wood', 'other');
        when 'features' then
          v_ok := jsonb_typeof(v_value) = 'array'
                  and jsonb_array_length(v_value) between 1 and 40
                  and not exists (select 1 from jsonb_array_elements(v_value) f
                                   where jsonb_typeof(f) <> 'string'
                                      or (f #>> '{}') !~ '^[a-z0-9]+(_[a-z0-9]+)*$'
                                      or char_length(f #>> '{}') > 40)
                  and (select count(distinct f) from jsonb_array_elements(v_value) f) = jsonb_array_length(v_value);
        when 'latitude'         then v_ok := v_num between -90 and 90;
        when 'longitude'        then v_ok := v_num between -180 and 180;
        when 'price'            then v_ok := v_num > 0 and v_num <= 100000000000;
        when 'area_sqm'         then v_ok := v_num > 0 and v_num < 100000;
        when 'living_area_sqm'  then v_ok := v_num > 0 and v_num < 100000;
        when 'land_area_sqm'    then v_ok := v_num > 0 and v_num < 1000000000;
        when 'ceiling_height_m' then v_ok := v_num between 1.8 and 10;
        when 'rooms'            then v_ok := v_num = trunc(v_num) and v_num between 0 and 50;
        when 'bedrooms'         then v_ok := v_num = trunc(v_num) and v_num between 0 and 50;
        when 'bathrooms'        then v_ok := v_num = trunc(v_num) and v_num between 0 and 20;
        when 'open_balconies'   then v_ok := v_num = trunc(v_num) and v_num between 0 and 20;
        when 'closed_balconies' then v_ok := v_num = trunc(v_num) and v_num between 0 and 20;
        when 'floor'            then v_ok := v_num = trunc(v_num) and v_num between -5 and 200;
        when 'total_floors'     then v_ok := v_num = trunc(v_num) and v_num between 1 and 200;
        when 'year_built'       then v_ok := v_num = trunc(v_num)
                                             and v_num between 1800 and extract(year from now())::integer + 5;
      end case;
    end if;
    if not coalesce(v_ok, false) then
      v_issues := v_issues || extraction_issue('error', 'invalid_value', v_name, 'value has the wrong type or is out of range');
      continue;
    end if;

    if v_status = 'uncertain' then
      v_issues := v_issues || extraction_issue('warning', 'uncertain_value', v_name,
                                               'the agent expressed uncertainty; value kept out of property data');
    else
      v_property := v_property || jsonb_build_object(v_name, v_value);
    end if;
  end loop;

  -- conflicts
  v_conflicts := coalesce(p_output -> 'conflicts', '[]'::jsonb);
  if jsonb_typeof(v_conflicts) <> 'array' then
    v_issues := v_issues || extraction_issue('error', 'invalid_conflicts', null, 'conflicts must be an array');
  else
    for v_conflict in select c from jsonb_array_elements(v_conflicts) c loop
      if jsonb_typeof(v_conflict) <> 'object'
         or (v_conflict ->> 'field') is null or (v_conflict ->> 'field') <> all (v_all)
         or jsonb_typeof(v_conflict -> 'values') <> 'array' or jsonb_array_length(v_conflict -> 'values') < 2
         or jsonb_typeof(v_conflict -> 'source_messages') <> 'array'
         or coalesce(v_conflict ->> 'resolution', '') not in ('latest_correction', 'unresolved')
         or exists (select 1 from jsonb_object_keys(v_conflict) k
                     where k not in ('field', 'values', 'source_messages', 'resolution', 'note'))
         or exists (select 1 from jsonb_array_elements(v_conflict -> 'source_messages') e
                     where jsonb_typeof(e) <> 'number' or (e #>> '{}')::numeric < 1 or (e #>> '{}')::numeric > v_max_seq)
      then
        v_issues := v_issues || extraction_issue('error', 'invalid_conflict', left(v_conflict ->> 'field', 60),
                                                 'conflict needs field, >= 2 values, source_messages and resolution');
        continue;
      end if;

      v_name := v_conflict ->> 'field';
      v_conflicted := v_conflicted || v_name;
      if v_conflict ->> 'resolution' = 'unresolved' then
        v_unresolved := true;
        if coalesce(v_statuses ->> v_name, '') <> 'conflicting' then
          v_issues := v_issues || extraction_issue('error', 'conflict_status_mismatch', v_name,
                                                   'an unresolved conflict requires field status conflicting');
        end if;
      else
        v_issues := v_issues || extraction_issue('warning', 'corrected_value', v_name,
                                                 'the agent corrected this value; the latest statement was used');
        if coalesce(v_statuses ->> v_name, '') in ('conflicting', 'unknown') then
          v_issues := v_issues || extraction_issue('error', 'conflict_status_mismatch', v_name,
                                                   'a resolved conflict requires the corrected value');
        end if;
      end if;
    end loop;
  end if;

  for v_name in select key from jsonb_each_text(v_statuses) where value = 'conflicting' loop
    v_unresolved := true;
    if v_name <> all (v_conflicted) then
      v_issues := v_issues || extraction_issue('error', 'conflict_missing', v_name,
                                               'a conflicting field needs an entry in conflicts');
    end if;
  end loop;

  if p_output ? 'notes' and (jsonb_typeof(p_output -> 'notes') <> 'array'
      or jsonb_array_length(p_output -> 'notes') > 20
      or exists (select 1 from jsonb_array_elements(p_output -> 'notes') n
                  where jsonb_typeof(n) <> 'string' or char_length(n #>> '{}') > 500)) then
    v_issues := v_issues || extraction_issue('error', 'invalid_notes', null, 'notes must be up to 20 short strings');
  end if;
  if p_output ? 'languages' and (jsonb_typeof(p_output -> 'languages') <> 'array'
      or jsonb_array_length(p_output -> 'languages') > 5
      or exists (select 1 from jsonb_array_elements(p_output -> 'languages') l
                  where jsonb_typeof(l) <> 'string' or (l #>> '{}') !~ '^[a-z]{2,3}$')) then
    v_issues := v_issues || extraction_issue('error', 'invalid_languages', null, 'languages must be ISO 639 codes');
  end if;

  -- cross-field rules on trusted values
  if (v_property ? 'latitude') <> (v_property ? 'longitude') then
    v_issues := v_issues || extraction_issue('error', 'coordinates_incomplete', 'latitude', 'latitude and longitude go together');
  end if;
  if (v_property ->> 'floor')::numeric > (v_property ->> 'total_floors')::numeric then
    v_issues := v_issues || extraction_issue('error', 'floor_above_total', 'floor', 'floor exceeds total_floors');
  end if;
  if (v_property ->> 'living_area_sqm')::numeric > (v_property ->> 'area_sqm')::numeric then
    v_issues := v_issues || extraction_issue('error', 'living_area_above_total', 'living_area_sqm',
                                             'living area exceeds total area');
  end if;
  if v_property ->> 'intent' = 'buy' and v_property ? 'price_period' then
    v_issues := v_issues || extraction_issue('error', 'sale_with_price_period', 'price_period', 'a sale price has no period');
  end if;
  if v_property ->> 'intent' = 'rent' and v_property ? 'price' and not v_property ? 'price_period' then
    v_issues := v_issues || extraction_issue('warning', 'rent_without_period', 'price_period', 'rental period not stated');
  end if;

  foreach v_name in array c_critical loop
    if not v_property ? v_name then
      v_incomplete := true;
      v_issues := v_issues || extraction_issue('review', 'missing_critical_field', v_name,
                                               'required before a listing could be created');
    end if;
  end loop;

  v_result := case
                when exists (select 1 from jsonb_array_elements(v_issues) i where i ->> 'severity' = 'error') then 'invalid'
                when v_unresolved then 'conflicting'
                when v_incomplete then 'incomplete'
                else 'valid'
              end;

  return jsonb_build_object(
    'status', v_result,
    'issues', v_issues,
    'statuses', v_statuses,
    'property', case when v_result = 'invalid' then '{}'::jsonb else v_property end);
end;
$function$;

-- ------------------------------------------------------------------ 2. required fields
-- Facts a listing must state before it is published automatically, per property type.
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
        array['district', 'area_sqm', 'living_area_sqm', 'rooms', 'floor', 'total_floors', 'ceiling_height_m',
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

-- The required facts of a property that are still unknown (plus unresolved conflicts), in a stable order.
create or replace function public.listing_missing_fields(p_property_id uuid)
returns text[]
language plpgsql
stable
set search_path to 'public', 'pg_temp'
as $function$
declare
  p          properties%rowtype;
  v_row      jsonb;
  v_required text[];
  v_missing  text[] := '{}';
  v_name     text;
  v_edited   jsonb;
begin
  select * into p from properties where id = p_property_id;
  if p.id is null then
    return null;
  end if;
  v_row := to_jsonb(p);

  foreach v_name in array array['intent', 'property_type', 'price', 'currency', 'city'] loop
    if v_row -> v_name is null or jsonb_typeof(v_row -> v_name) = 'null' then
      v_missing := v_missing || v_name;
    end if;
  end loop;
  if p.intent = 'rent' and p.price_period is null then
    v_missing := v_missing || 'price_period'::text;
  end if;

  if p.property_type is not null then
    v_required := listing_required_fields(p.agency_id, p.property_type);
    foreach v_name in array v_required loop
      continue when v_name = any (v_missing);
      if v_name = 'balconies' then
        if p.open_balconies is null and p.closed_balconies is null then v_missing := v_missing || v_name; end if;
      elsif v_name = 'garage_basement_storage' then
        if p.has_garage is null and p.has_basement is null and p.has_storage_room is null then
          v_missing := v_missing || v_name;
        end if;
      elsif v_name = 'has_elevator' then
        -- "a building of five floors has no elevator": only taller buildings must say
        if p.has_elevator is null and (p.total_floors is null or p.total_floors > 5) then
          v_missing := v_missing || v_name;
        end if;
      elsif v_name = 'district' then
        -- outside Yerevan the town itself is the community
        if p.district is null and lower(coalesce(p.city, 'yerevan')) = 'yerevan' then
          v_missing := v_missing || v_name;
        end if;
      elsif v_row ? v_name and jsonb_typeof(v_row -> v_name) = 'null' then
        v_missing := v_missing || v_name;
      end if;
    end loop;
  end if;

  -- an unresolved conflict of the latest extraction is missing until someone supplies the value
  if p.source = 'whatsapp' then
    v_edited := coalesce(p.metadata -> 'admin' -> 'edited_fields', '[]'::jsonb)
                || coalesce(p.metadata -> 'automation' -> 'agent_filled_fields', '[]'::jsonb);
    for v_name in
      select distinct c ->> 'field'
        from extraction_results er,
             jsonb_array_elements(coalesce(er.extracted_data -> 'conflicts', '[]'::jsonb)) c
       where er.id = (select x.id from extraction_results x where x.property_id = p.id
                       order by x.created_at desc limit 1)
         and c ->> 'resolution' is distinct from 'latest_correction'
    loop
      continue when v_name is null or v_name = any (v_missing) or v_edited ? v_name;
      if v_row ? v_name and jsonb_typeof(v_row -> v_name) = 'null' then
        v_missing := v_missing || v_name;
      end if;
    end loop;
  end if;

  return v_missing;
end;
$function$;

-- Armenian labels for the messages sent to agents.
create or replace function public.listing_field_labels_hy(p_fields text[])
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select coalesce(jsonb_agg(coalesce(l.label, f) order by o), '[]'::jsonb)
    from unnest(p_fields) with ordinality as t(f, o)
    left join (values
      ('intent', 'վաճառք, թե վարձակալություն'),
      ('property_type', 'գույքի տեսակը (բնակարան, առանձնատուն…)'),
      ('price', 'գինը'),
      ('currency', 'գնի արժույթը (դրամ / դոլար)'),
      ('price_period', 'վարձի ժամկետը (ամսական / օրական)'),
      ('city', 'քաղաքը'),
      ('district', 'համայնքը (թաղամասը)'),
      ('area_sqm', 'ընդհանուր մակերեսը (քմ)'),
      ('living_area_sqm', 'բնակելի մակերեսը (քմ)'),
      ('land_area_sqm', 'հողատարածքի մակերեսը'),
      ('rooms', 'սենյակների քանակը'),
      ('floor', 'հարկը'),
      ('total_floors', 'շենքի հարկայնությունը'),
      ('ceiling_height_m', 'առաստաղների բարձրությունը'),
      ('is_new_building', 'նորակառույց է, թե ոչ'),
      ('building_type', 'շինության տեսակը (քար / պանել / մոնոլիտ)'),
      ('has_elevator', 'վերելակ կա՞'),
      ('is_furnished', 'կահույքով է, թե առանց'),
      ('has_appliances', 'կենցաղային տեխնիկա կա՞'),
      ('is_renovated', 'վերանորոգված է, թե ոչ'),
      ('balconies', 'պատշգամբներ (փակ և բաց)'),
      ('garage_basement_storage', 'ավտոտնակ, նկուղ, խորդանոց'),
      ('bedrooms', 'ննջասենյակների քանակը'),
      ('bathrooms', 'սանհանգույցների քանակը'),
      ('year_built', 'կառուցման տարին'),
      ('address', 'հասցեն'),
      ('price_negotiable', 'գինը սակարկելի՞ է'),
      ('open_balconies', 'բաց պատշգամբների քանակը'),
      ('closed_balconies', 'փակ պատշգամբների քանակը'),
      ('has_garage', 'ավտոտնակ կա՞'),
      ('has_basement', 'նկուղ կա՞'),
      ('has_storage_room', 'խորդանոց կա՞')
    ) as l(key, label) on l.key = f;
$function$;

-- ------------------------------------------------------------------ publication check
create or replace function public.property_publication_check(p_property_id uuid)
returns jsonb
language plpgsql
stable
set search_path to 'public', 'pg_temp'
as $function$
declare
  p          properties%rowtype;
  g          agents%rowtype;
  v_er       extraction_results%rowtype;
  v_blockers text[] := '{}';
  v_warnings text[] := '{}';
  v_images   integer;
  v_pending  integer := 0;
  v_filled   jsonb;
  v_row      jsonb;
begin
  select * into p from properties where id = p_property_id;
  if p.id is null then
    return jsonb_build_object('publishable', false, 'blockers', jsonb_build_array('not_found'));
  end if;
  v_row := to_jsonb(p);

  if p.listing_status = 'published' then v_blockers := v_blockers || 'already_published'::text;
  elsif p.listing_status = 'archived' then v_blockers := v_blockers || 'archived'::text;
  elsif p.listing_status = 'paused' then v_blockers := v_blockers || 'paused'::text;
  end if;
  if p.agency_id is null then
    v_blockers := v_blockers || 'no_agency'::text;
  elsif not exists (select 1 from agencies a where a.id = p.agency_id) then
    v_blockers := v_blockers || 'agency_missing'::text;
  elsif not exists (select 1 from agencies a where a.id = p.agency_id and a.is_active) then
    v_blockers := v_blockers || 'agency_inactive'::text;
  end if;
  if p.agent_id is not null then
    select * into g from agents where id = p.agent_id;
    if g.id is null or g.agency_id is distinct from p.agency_id then v_blockers := v_blockers || 'agent_agency_mismatch'::text;
    elsif not g.is_active then v_blockers := v_blockers || 'agent_inactive'::text;
    end if;
  end if;
  if p.review_status is distinct from 'approved' then v_blockers := v_blockers || 'not_approved'::text; end if;
  if p.title is null then v_blockers := v_blockers || 'missing_title'::text; end if;
  if p.intent is null then v_blockers := v_blockers || 'missing_intent'::text; end if;
  if p.property_type is null then v_blockers := v_blockers || 'missing_property_type'::text; end if;
  if p.city is null then v_blockers := v_blockers || 'missing_city'::text; end if;
  if p.price is null then v_blockers := v_blockers || 'missing_price'::text; end if;
  if p.currency is null then v_blockers := v_blockers || 'missing_currency'::text; end if;

  if p.source = 'whatsapp' then
    select * into v_er from extraction_results where property_id = p.id order by created_at desc limit 1;
    -- incomplete / conflicting extractions are fine once the facts are on the property itself
    if v_er.id is null or v_er.status <> 'succeeded' or v_er.validation_status = 'invalid' then
      v_blockers := v_blockers || 'extraction_not_valid'::text;
    else
      v_filled := coalesce(p.metadata -> 'admin' -> 'edited_fields', '[]'::jsonb)
                  || coalesce(p.metadata -> 'automation' -> 'agent_filled_fields', '[]'::jsonb);
      if exists (select 1 from jsonb_array_elements(coalesce(v_er.extracted_data -> 'conflicts', '[]'::jsonb)) c
                  where c ->> 'resolution' is distinct from 'latest_correction'
                    and not (v_filled ? (c ->> 'field'))
                    and (not (v_row ? (c ->> 'field')) or jsonb_typeof(v_row -> (c ->> 'field')) = 'null')) then
        v_blockers := v_blockers || 'unresolved_conflict'::text;
      end if;
    end if;
    if p.created_from_session_id is not null and v_er.id is not null and exists (
         select 1 from extraction_results x
          where x.session_id = p.created_from_session_id and x.created_at > v_er.created_at) then
      v_warnings := v_warnings || 'newer_extraction_not_applied'::text;
    end if;
    -- photos still on their way to this draft (they can only attach while it is a draft)
    select count(*) into v_pending
      from whatsapp_media wm
      join whatsapp_messages m on m.id = wm.message_id
     where m.session_id = p.created_from_session_id
       and (wm.download_status in ('received', 'downloading', 'downloaded', 'validating', 'attaching', 'uploaded')
            or (wm.download_status = 'validated'
                and coalesce((media_property_association(wm.id) ->> 'eligible')::boolean, false)));
    if v_pending > 0 then v_blockers := v_blockers || 'media_processing'::text; end if;
  end if;

  select count(*) into v_images from property_images where property_id = p.id;
  if v_images = 0 then v_warnings := v_warnings || 'no_images'::text; end if;

  return jsonb_build_object('publishable', cardinality(v_blockers) = 0, 'blockers', to_jsonb(v_blockers),
                            'warnings', to_jsonb(v_warnings), 'image_count', v_images, 'pending_media', v_pending,
                            'listing_status', p.listing_status, 'review_status', p.review_status,
                            'state_version', p.state_version);
end;
$function$;

-- ------------------------------------------------------------------ drafts from incomplete extractions
create or replace function public.record_extraction_result(p_attempt_id uuid, p_provider text, p_model text,
                                                           p_prompt_version text, p_raw_output text,
                                                           p_correlation_id text default null::text)
returns jsonb
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_session   submission_sessions%rowtype;
  v_existing  extraction_results%rowtype;
  v_built     jsonb;
  v_hash      text;
  v_text      text;
  v_json      jsonb;
  v_val       jsonb;
  v_vstatus   text;
  v_ids       uuid[];
  v_media     jsonb;
  v_data      jsonb;
  v_result    uuid;
  v_next      text;
  v_event     text;
  v_corr      text := left(nullif(btrim(p_correlation_id), ''), 200);
begin
  if p_attempt_id is null
     or coalesce(btrim(p_provider), '') = '' or char_length(p_provider) > 60
     or coalesce(btrim(p_model), '') = '' or char_length(p_model) > 120
     or coalesce(p_prompt_version, '') !~ '^[a-z0-9][a-z0-9.-]{0,59}$' then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_request');
  end if;

  -- Lock first, then check for an existing result: a concurrent call for the same attempt waits here
  -- and then sees the committed result (idempotent), never a second insert.
  select * into v_session from submission_sessions where processing_attempt_id = p_attempt_id for update;

  select * into v_existing from extraction_results where attempt_id = p_attempt_id;
  if v_existing.id is not null then
    return jsonb_build_object('ok', true, 'outcome', 'duplicate', 'extraction_result_id', v_existing.id,
                              'status', v_existing.status, 'validation_status', v_existing.validation_status);
  end if;

  if v_session.id is null or v_session.status <> 'processing' then
    insert into automation_events (event_type, severity, source, correlation_id, details)
    values ('extraction.stale_attempt', 'warning', 'n8n', v_corr, jsonb_build_object('attempt_id', p_attempt_id));
    return jsonb_build_object('ok', false, 'outcome', 'stale_attempt');
  end if;

  v_built := build_extraction_input(v_session.id);
  v_hash := encode(sha256(convert_to((v_built -> 'input')::text, 'UTF8')), 'hex');
  if v_hash <> v_session.processing_input_hash then
    return apply_extraction_failure(v_session.id, 'failed', 'input_changed',
                                    'session messages changed while processing', p_provider, p_model,
                                    p_prompt_version, p_raw_output, v_corr);
  end if;

  -- Parse untrusted output. Only a single surrounding ``` fence is tolerated.
  if char_length(coalesce(p_raw_output, '')) > 200000 then
    return apply_extraction_failure(v_session.id, 'invalid_output', 'output_too_large', 'model output exceeds 200000 characters',
                                    p_provider, p_model, p_prompt_version, left(p_raw_output, 200000), v_corr);
  end if;
  v_text := btrim(coalesce(p_raw_output, ''));
  if v_text ~ '^```' then
    v_text := btrim(regexp_replace(regexp_replace(v_text, '^```[a-zA-Z]*', ''), '```$', ''));
  end if;
  begin
    v_json := v_text::jsonb;
  exception when others then
    v_json := null;
  end;
  if v_json is null or jsonb_typeof(v_json) <> 'object' or jsonb_typeof(v_json -> 'fields') <> 'object' then
    return apply_extraction_failure(v_session.id, 'invalid_output',
                                    case when v_json is null then 'malformed_json' else 'invalid_structure' end,
                                    'model output is not a JSON object with a fields object',
                                    p_provider, p_model, p_prompt_version, p_raw_output, v_corr);
  end if;

  v_val := validate_property_extraction(v_json, v_built -> 'input');
  v_vstatus := v_val ->> 'status';
  v_ids := array(select (jsonb_array_elements_text(v_built -> 'message_ids'))::uuid);

  select coalesce(jsonb_agg(med || jsonb_build_object('seq', (msg ->> 'seq')::int) order by (msg ->> 'seq')::int), '[]'::jsonb)
    into v_media
    from jsonb_array_elements(v_built -> 'input' -> 'messages') msg,
         jsonb_array_elements(coalesce(msg -> 'media', '[]'::jsonb)) med;

  v_data := jsonb_build_object(
    'schema_version', '1',
    'property',  v_val -> 'property',
    'fields',    v_json -> 'fields',
    'conflicts', coalesce(v_json -> 'conflicts', '[]'::jsonb),
    'notes',     coalesce(v_json -> 'notes', '[]'::jsonb),
    'languages', coalesce(v_json -> 'languages', '[]'::jsonb),
    'media',     v_media,
    -- provenance comes from the database, never from the model
    'source', jsonb_build_object('channel', 'whatsapp', 'agency_id', v_session.agency_id,
                                 'agent_id', v_session.agent_id, 'session_id', v_session.id,
                                 'input_message_ids', to_jsonb(v_ids)));

  insert into extraction_results (agency_id, session_id, provider, model, prompt_version, input_message_ids, status,
                                  extracted_data, confidence, validation_status, validation_errors, attempt_id,
                                  attempt_number, schema_version, input_hash, raw_output)
  values (v_session.agency_id, v_session.id, btrim(p_provider), btrim(p_model), p_prompt_version, v_ids, 'succeeded',
          v_data, jsonb_build_object('field_status', v_val -> 'statuses'), v_vstatus, v_val -> 'issues',
          p_attempt_id, v_session.processing_attempts, '1', v_hash, p_raw_output)
  returning id into v_result;

  -- incomplete and conflicting results become drafts too (the agent is asked for the rest)
  v_next := case when v_vstatus in ('valid', 'incomplete', 'conflicting') then 'completed' else 'needs_review' end;
  update submission_sessions
     set status = v_next,
         closed_at = case when v_next = 'completed' then now() end,
         processing_attempt_id = null, processing_started_at = null, processing_input_hash = null,
         last_error = null
   where id = v_session.id;

  update whatsapp_messages set processing_status = 'processed'
   where id = any (v_ids) and processing_status in ('buffered', 'processing');

  v_event := case v_vstatus when 'valid' then 'extraction.succeeded' when 'incomplete' then 'extraction.incomplete'
                            when 'conflicting' then 'extraction.conflicted' else 'extraction.invalid' end;
  insert into automation_events (agency_id, event_type, severity, source, session_id, correlation_id, details)
  values (v_session.agency_id, v_event, case when v_vstatus = 'invalid' then 'warning' else 'info' end, 'n8n',
          v_session.id, v_corr,
          jsonb_build_object('attempt_id', p_attempt_id, 'attempt_number', v_session.processing_attempts,
                             'extraction_result_id', v_result, 'validation_status', v_vstatus,
                             'error_count', (select count(*) from jsonb_array_elements(v_val -> 'issues') i where i ->> 'severity' = 'error'),
                             'review_count', (select count(*) from jsonb_array_elements(v_val -> 'issues') i where i ->> 'severity' = 'review'),
                             'warning_count', (select count(*) from jsonb_array_elements(v_val -> 'issues') i where i ->> 'severity' = 'warning'),
                             'provider', btrim(p_provider), 'model', btrim(p_model), 'prompt_version', p_prompt_version));

  return jsonb_build_object('ok', true, 'outcome', 'recorded', 'extraction_result_id', v_result,
                            'validation_status', v_vstatus, 'session_status', v_next);
end;
$function$;

-- A draft needs a minimum of listing facts: what it is or the deal, and at least one hard fact.
create or replace function public.extraction_draftable(p jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select jsonb_typeof(p) = 'object'
     and (p ? 'intent' or p ? 'property_type')
     and (p ? 'price' or p ? 'area_sqm' or p ? 'rooms' or p ? 'land_area_sqm' or p ? 'district');
$function$;

create or replace function public.generate_pending_property_drafts(p_limit integer default 5, p_correlation_id text default null::text)
returns jsonb
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
declare
  r         record;
  v_results jsonb := '[]'::jsonb;
begin
  for r in
    select e.id
      from extraction_results e
      join submission_sessions s on s.id = e.session_id
     where e.status = 'succeeded'
       and e.validation_status in ('valid', 'incomplete', 'conflicting')
       and extraction_draftable(e.extracted_data -> 'property')
       and e.property_id is null
       and s.status = 'completed'
       and s.property_id is null
       and not exists (select 1 from extraction_results x
                        where x.session_id = e.session_id and x.id <> e.id and x.created_at >= e.created_at)
     order by e.created_at, e.id
     limit greatest(1, least(coalesce(p_limit, 5), 50))
  loop
    v_results := v_results || jsonb_build_array(generate_property_draft(r.id, p_correlation_id)
                                                || jsonb_build_object('extraction_result_id', r.id));
  end loop;
  return jsonb_build_object('ok', true, 'processed', jsonb_array_length(v_results), 'results', v_results);
end;
$function$;

-- Facts the AI listed as features also answer the matching yes/no questions.
create or replace function public.property_facts_from_features(p jsonb)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select p
    || case when not p ? 'has_elevator' and p -> 'features' ? 'elevator' then '{"has_elevator": true}'::jsonb else '{}' end
    || case when not p ? 'is_furnished' and p -> 'features' ? 'furnished' then '{"is_furnished": true}'::jsonb
            when not p ? 'is_furnished' and p -> 'features' ? 'unfurnished' then '{"is_furnished": false}'::jsonb
            else '{}' end
    || case when not p ? 'is_renovated' and p -> 'features' ? 'renovated' then '{"is_renovated": true}'::jsonb else '{}' end
    || case when not p ? 'is_new_building' and p -> 'features' ? 'new_building' then '{"is_new_building": true}'::jsonb else '{}' end
    || case when not p ? 'has_garage' and p -> 'features' ? 'garage' then '{"has_garage": true}'::jsonb else '{}' end
    || case when not p ? 'has_basement' and p -> 'features' ? 'basement' then '{"has_basement": true}'::jsonb else '{}' end
    || case when not p ? 'has_storage_room' and p -> 'features' ? 'storage' then '{"has_storage_room": true}'::jsonb else '{}' end;
$function$;

create or replace function public.generate_property_draft(p_extraction_result_id uuid, p_correlation_id text default null::text)
returns jsonb
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
declare
  c_max_failures constant integer := 3;
  v_corr       text := left(nullif(btrim(p_correlation_id), ''), 200);
  v_er         extraction_results%rowtype;
  v_session    submission_sessions%rowtype;
  v_existing   properties%rowtype;
  v_agent      agents%rowtype;
  v_p          jsonb;
  v_reason     text;
  v_gen_title  text;
  v_ai_title   text;
  v_title      text;
  v_title_src  text;
  v_slug_base  text;
  v_slug       text;
  v_n          integer;
  v_id         uuid;
  v_features   text[];
  v_constraint text;
  v_sqlstate   text;
  v_message    text;
  v_failures   integer;
  v_city_default boolean := false;
begin
  if p_extraction_result_id is null then
    return jsonb_build_object('ok', false, 'outcome', 'rejected', 'reason', 'invalid_request');
  end if;

  select * into v_er from extraction_results where id = p_extraction_result_id;
  if v_er.id is null then
    return jsonb_build_object('ok', false, 'outcome', 'rejected', 'reason', 'extraction_not_found');
  end if;

  -- One generation at a time per session: everything below runs under this row lock.
  select * into v_session from submission_sessions where id = v_er.session_id for update;

  -- ---------------------------------------------------------- idempotency
  select * into v_existing from properties where created_from_session_id = v_session.id;
  if v_existing.id is not null then
    if v_er.property_id = v_existing.id then
      insert into automation_events (agency_id, event_type, severity, source, session_id, property_id, correlation_id, details)
      values (v_session.agency_id, 'property.generation_duplicate', 'info', 'n8n', v_session.id, v_existing.id, v_corr,
              jsonb_build_object('extraction_result_id', v_er.id, 'attempt_id', v_er.attempt_id));
      return jsonb_build_object('ok', true, 'outcome', 'duplicate', 'property_id', v_existing.id, 'slug', v_existing.slug,
                                'listing_status', v_existing.listing_status, 'review_status', v_existing.review_status);
    end if;

    insert into automation_events (agency_id, event_type, severity, source, session_id, property_id, correlation_id, details)
    values (v_session.agency_id, 'property.update_rejected', 'warning', 'n8n', v_session.id, v_existing.id, v_corr,
            jsonb_build_object('extraction_result_id', v_er.id, 'attempt_id', v_er.attempt_id,
                               'reason', 'update_not_supported'));
    if v_session.status = 'completed' then
      update submission_sessions set status = 'needs_review', closed_at = null, last_error = 'property_update_not_supported'
       where id = v_session.id;
    end if;
    return jsonb_build_object('ok', false, 'outcome', 'rejected', 'reason', 'update_not_supported',
                              'property_id', v_existing.id);
  end if;

  -- ---------------------------------------------------------- eligibility
  v_reason := case
    when v_er.status <> 'succeeded' then 'extraction_not_succeeded'
    when v_er.validation_status not in ('valid', 'incomplete', 'conflicting') then 'extraction_not_valid'
    when not extraction_draftable(v_er.extracted_data -> 'property') then 'not_enough_facts'
    when v_session.status <> 'completed' then 'session_not_completed'
    when exists (select 1 from extraction_results x
                  where x.session_id = v_session.id and x.id <> v_er.id and x.created_at >= v_er.created_at)
      then 'stale_extraction'
    when v_er.property_id is not null or v_session.property_id is not null then 'already_linked'
    when v_er.extracted_data -> 'source' ->> 'session_id' is distinct from v_session.id::text
      or v_er.agency_id <> v_session.agency_id then 'provenance_mismatch'
  end;
  if v_reason is not null then
    insert into automation_events (agency_id, event_type, severity, source, session_id, correlation_id, details)
    values (v_session.agency_id, 'property.generation_rejected', 'info', 'n8n', v_session.id, v_corr,
            jsonb_build_object('extraction_result_id', v_er.id, 'attempt_id', v_er.attempt_id, 'reason', v_reason,
                               'validation_status', v_er.validation_status, 'session_status', v_session.status));
    return jsonb_build_object('ok', false, 'outcome', 'rejected', 'reason', v_reason);
  end if;

  -- ---------------------------------------------------------- ownership (never from AI output)
  select * into v_agent from agents where id = v_session.agent_id;
  if v_agent.id is null or not v_agent.is_active or v_agent.agency_id <> v_session.agency_id
     or not exists (select 1 from agencies a where a.id = v_session.agency_id and a.is_active) then
    insert into automation_events (agency_id, event_type, severity, source, session_id, correlation_id, details)
    values (v_session.agency_id, 'property.ownership_failed', 'warning', 'n8n', v_session.id, v_corr,
            jsonb_build_object('extraction_result_id', v_er.id, 'attempt_id', v_er.attempt_id,
                               'reason', case when v_agent.id is null then 'agent_missing'
                                              when not v_agent.is_active then 'agent_inactive'
                                              when v_agent.agency_id <> v_session.agency_id then 'agency_mismatch'
                                              when not exists (select 1 from agencies a
                                                                where a.id = v_session.agency_id) then 'agency_missing'
                                              when not exists (select 1 from agencies a
                                                                where a.id = v_session.agency_id and a.is_active)
                                                then 'agency_inactive'
                                              else 'agency_mismatch' end));
    update submission_sessions set status = 'needs_review', closed_at = null, last_error = 'property_ownership_failed'
     where id = v_session.id;
    return jsonb_build_object('ok', false, 'outcome', 'rejected', 'reason', 'ownership_failed');
  end if;

  -- ---------------------------------------------------------- mapping input: validated values only
  v_p := property_facts_from_features(v_er.extracted_data -> 'property');
  -- the agency works in Yerevan: a listing that names no city is in Yerevan (as the review card did before)
  if not v_p ? 'city' then
    v_p := v_p || '{"city": "Yerevan"}'::jsonb;
    v_city_default := true;
  end if;

  insert into automation_events (agency_id, event_type, severity, source, session_id, correlation_id, details)
  values (v_session.agency_id, 'property.generation_started', 'info', 'n8n', v_session.id, v_corr,
          jsonb_build_object('extraction_result_id', v_er.id, 'attempt_id', v_er.attempt_id,
                             'validation_status', v_er.validation_status));

  begin
    -- title: deterministic unless the AI title is fully backed by validated fields
    v_gen_title := property_draft_title(v_p);
    v_ai_title  := nullif(btrim(v_p ->> 'title'), '');
    if v_ai_title is not null and property_title_supported(v_ai_title, v_p) then
      v_title := v_ai_title;
      v_title_src := 'ai_validated';
    else
      v_title := v_gen_title;
      v_title_src := case when v_ai_title is null then 'generated' else 'generated_ai_rejected' end;
    end if;

    select coalesce(array_agg(f order by o), '{}') into v_features
      from jsonb_array_elements_text(coalesce(v_p -> 'features', '[]')) with ordinality as t(f, o);

    -- slug: from the deterministic title (independent of AI wording); first free of base, base-2, base-3, ...
    v_slug_base := property_slug_base(coalesce(v_gen_title,
                     initcap(replace(coalesce(v_p ->> 'property_type', 'property'), '_', ' ')) || ' listing in '
                     || concat_ws(' ', v_p ->> 'district', v_p ->> 'city')));
    v_n := 1;
    loop
      v_slug := case when v_n = 1 then v_slug_base
                     else regexp_replace(left(v_slug_base, 80 - char_length(v_n::text) - 1), '-+$', '') || '-' || v_n end;
      if not exists (select 1 from properties where slug = v_slug) then
        begin
          insert into properties (
            slug, title, description, intent, property_type, country, city, district, address,
            latitude, longitude, price, currency, price_negotiable, price_period,
            area_sqm, land_area_sqm, rooms, bedrooms, bathrooms, floor, total_floors, year_built, features,
            living_area_sqm, ceiling_height_m, building_type, is_new_building, has_elevator, is_furnished,
            has_appliances, is_renovated, open_balconies, closed_balconies, has_garage, has_basement, has_storage_room,
            listing_status, review_status, source, agency_id, agent_id, created_from_session_id, metadata)
          values (
            v_slug, v_title, v_p ->> 'description', v_p ->> 'intent', v_p ->> 'property_type', v_p ->> 'country',
            v_p ->> 'city', v_p ->> 'district', v_p ->> 'address',
            (v_p ->> 'latitude')::numeric, (v_p ->> 'longitude')::numeric,
            (v_p ->> 'price')::numeric, v_p ->> 'currency', (v_p ->> 'price_negotiable')::boolean,
            case when v_p ->> 'intent' = 'rent' then v_p ->> 'price_period' end,
            (v_p ->> 'area_sqm')::numeric, (v_p ->> 'land_area_sqm')::numeric,
            (v_p ->> 'rooms')::smallint, (v_p ->> 'bedrooms')::smallint, (v_p ->> 'bathrooms')::smallint,
            (v_p ->> 'floor')::smallint, (v_p ->> 'total_floors')::smallint, (v_p ->> 'year_built')::smallint,
            v_features,
            (v_p ->> 'living_area_sqm')::numeric, (v_p ->> 'ceiling_height_m')::numeric, v_p ->> 'building_type',
            (v_p ->> 'is_new_building')::boolean, (v_p ->> 'has_elevator')::boolean, (v_p ->> 'is_furnished')::boolean,
            (v_p ->> 'has_appliances')::boolean, (v_p ->> 'is_renovated')::boolean,
            (v_p ->> 'open_balconies')::smallint, (v_p ->> 'closed_balconies')::smallint,
            (v_p ->> 'has_garage')::boolean, (v_p ->> 'has_basement')::boolean, (v_p ->> 'has_storage_room')::boolean,
            'draft', 'pending', 'whatsapp', v_session.agency_id, v_session.agent_id, v_session.id,
            jsonb_build_object('automation', jsonb_build_object(
              'generator', 'property-draft-v2',
              'review_required', false,
              'extraction_result_id', v_er.id,
              'extraction_attempt_id', v_er.attempt_id,
              'extraction_status', v_er.validation_status,
              'prompt_version', v_er.prompt_version,
              'model', v_er.model,
              'title_source', v_title_src,
              'city_defaulted', v_city_default)))
          returning id into v_id;
          exit;
        exception when unique_violation then
          get stacked diagnostics v_constraint = constraint_name;
          if v_constraint is distinct from 'properties_slug_key' then
            raise;
          end if;
          -- a concurrent insert took this slug: try the next suffix
        end;
      end if;
      v_n := v_n + 1;
      if v_n > 1000 then
        raise exception 'no free slug for base %', v_slug_base using errcode = 'check_violation';
      end if;
    end loop;

    update extraction_results set property_id = v_id where id = v_er.id;
    update submission_sessions set property_id = v_id, kind = 'create' where id = v_session.id;

    insert into automation_events (agency_id, event_type, severity, source, session_id, property_id, correlation_id, details)
    values (v_session.agency_id, 'property.draft_created', 'info', 'n8n', v_session.id, v_id, v_corr,
            jsonb_build_object('extraction_result_id', v_er.id, 'attempt_id', v_er.attempt_id, 'slug', v_slug,
                               'title_source', v_title_src, 'listing_status', 'draft', 'review_status', 'pending',
                               'extraction_status', v_er.validation_status));
  exception when others then
    get stacked diagnostics v_sqlstate = returned_sqlstate, v_message = message_text;
    -- Transient problems (timeouts, cancellations, lock/serialization conflicts, connection issues) propagate:
    -- nothing is written and the caller simply retries.
    if v_sqlstate in ('57014', '57P01', '40001', '40P01', '55P03', '53300') or v_sqlstate like '08%' then
      raise;
    end if;

    insert into automation_events (agency_id, event_type, severity, source, session_id, correlation_id, details)
    values (v_session.agency_id, 'property.generation_failed', 'error', 'n8n', v_session.id, v_corr,
            jsonb_build_object('extraction_result_id', v_er.id, 'attempt_id', v_er.attempt_id,
                               'sqlstate', v_sqlstate, 'error', redact_error_text(v_message)));

    select count(*) into v_failures from automation_events
     where event_type = 'property.generation_failed' and session_id = v_session.id
       and details ->> 'extraction_result_id' = v_er.id::text;

    if v_failures >= c_max_failures then
      update submission_sessions set status = 'needs_review', closed_at = null, last_error = 'property_generation_failed'
       where id = v_session.id;
      insert into automation_events (agency_id, event_type, severity, source, session_id, correlation_id, details)
      values (v_session.agency_id, 'property.generation_abandoned', 'error', 'n8n', v_session.id, v_corr,
              jsonb_build_object('extraction_result_id', v_er.id, 'failures', v_failures));
    end if;

    return jsonb_build_object('ok', false, 'outcome', 'failed', 'retryable', v_failures < c_max_failures,
                              'failures', v_failures);
  end;

  return jsonb_build_object('ok', true, 'outcome', 'created', 'property_id', v_id, 'slug', v_slug,
                            'listing_status', 'draft', 'review_status', 'pending', 'title_source', v_title_src);
end;
$function$;

-- ------------------------------------------------------------------ 3. automatic review
-- Called by n8n for every new WhatsApp draft (and again after an agent's answer).
-- complete  -> approved by 'automation' and published: {outcome: 'published'}
-- missing   -> one open listing_info_requests row:       {outcome: 'needs_info', ...}
-- otherwise -> left for the admin:                       {outcome: 'needs_admin', blockers}
create or replace function public.automation_review_property(p_property_id uuid, p_correlation_id text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  p          properties%rowtype;
  g          agents%rowtype;
  a          agencies%rowtype;
  v_missing  text[];
  v_check    jsonb;
  v_blockers text[];
  v_res      jsonb;
  v_req      listing_info_requests%rowtype;
  v_target   text;
  v_chat     bigint;
  v_group    bigint;
  v_corr     text := left(nullif(btrim(p_correlation_id), ''), 200);
begin
  select * into p from properties where id = p_property_id for update;
  if p.id is null then
    return jsonb_build_object('ok', false, 'outcome', 'not_found');
  end if;
  select * into g from agents where id = p.agent_id;
  select * into a from agencies where id = p.agency_id;

  if p.listing_status <> 'draft' or p.review_status <> 'pending' then
    return jsonb_build_object('ok', true, 'outcome', 'skipped', 'listing_status', p.listing_status,
                              'review_status', p.review_status, 'slug', p.slug);
  end if;

  v_missing := listing_missing_fields(p.id);

  if cardinality(v_missing) = 0 then
    v_check := property_publication_check(p.id);
    select coalesce(array_agg(b), '{}') into v_blockers
      from jsonb_array_elements_text(v_check -> 'blockers') b where b <> 'not_approved';
    if cardinality(v_blockers) > 0 then
      perform property_event(p, 'property.auto_publish_blocked', 'info', 'n8n', v_corr,
                             jsonb_build_object('blockers', to_jsonb(v_blockers)));
      return jsonb_build_object('ok', true, 'outcome', 'needs_admin', 'blockers', to_jsonb(v_blockers),
                                'slug', p.slug, 'title', p.title);
    end if;

    v_res := admin_review_property(p.id, 'approve', null, p.state_version, 'automation');
    if not coalesce((v_res ->> 'ok')::boolean, false) then
      return jsonb_build_object('ok', false, 'outcome', 'needs_admin', 'blockers', jsonb_build_array('review_failed'),
                                'detail', v_res, 'slug', p.slug);
    end if;
    v_res := admin_publish_property(p.id, (v_res ->> 'state_version')::integer, 'automation');
    if not coalesce((v_res ->> 'ok')::boolean, false) then
      -- leave it for the admin, back in the review queue
      update properties set review_status = 'pending', reviewed_at = null, reviewed_by = null where id = p.id;
      return jsonb_build_object('ok', true, 'outcome', 'needs_admin',
                                'blockers', coalesce(v_res -> 'blockers', jsonb_build_array('publish_failed')),
                                'slug', p.slug, 'title', p.title);
    end if;
    update listing_info_requests set status = 'completed', completed_at = now(), missing_fields = '{}'
     where property_id = p.id and status = 'open';
    return jsonb_build_object('ok', true, 'outcome', 'published', 'slug', p.slug, 'title', p.title,
                              'property_id', p.id, 'state_version', (v_res ->> 'state_version')::integer,
                              'agent_name', g.name, 'agent_chat_id', g.telegram_chat_id);
  end if;

  -- something is missing: (re)open the request for the agent
  v_group := case when (a.settings ->> 'telegram_group_chat_id') ~ '^-?[0-9]{1,20}$'
                  then (a.settings ->> 'telegram_group_chat_id')::bigint end;
  if v_group is not null then
    v_target := 'agent_group'; v_chat := v_group;
  elsif g.telegram_chat_id is not null then
    v_target := 'agent_dm'; v_chat := g.telegram_chat_id;
  else
    v_target := 'admin'; v_chat := null;
  end if;

  select * into v_req from listing_info_requests where property_id = p.id and status = 'open' for update;
  if v_req.id is null then
    insert into listing_info_requests (agency_id, property_id, agent_id, missing_fields, target, chat_id)
    values (p.agency_id, p.id, p.agent_id, v_missing, v_target, v_chat)
    returning * into v_req;
    perform property_event(p, 'property.info_requested', 'info', 'n8n', v_corr,
                           jsonb_build_object('request_id', v_req.id, 'missing', to_jsonb(v_missing), 'target', v_target));
  else
    update listing_info_requests set missing_fields = v_missing where id = v_req.id returning * into v_req;
  end if;

  return jsonb_build_object('ok', true, 'outcome', 'needs_info', 'request_id', v_req.id, 'property_id', p.id,
                            'slug', p.slug, 'title', p.title, 'missing', to_jsonb(v_missing),
                            'missing_labels', listing_field_labels_hy(v_missing),
                            'target', v_req.target, 'chat_id', v_req.chat_id,
                            'agent_name', g.name, 'agent_chat_id', g.telegram_chat_id,
                            'agent_username', g.telegram_username, 'state_version', p.state_version,
                            'replies', jsonb_array_length(v_req.replies));
end;
$function$;

-- n8n records where the request was sent, so a Telegram reply to it finds the listing.
-- p_admin_copy: the admin's copy of a request sent to the agent (the admin may answer it too);
-- null = decide by the chat (a follow-up in the request's own chat replaces its message, anywhere else the admin copy).
create or replace function public.listing_info_request_sent(p_request_id uuid, p_chat_id bigint, p_message_id bigint,
                                                            p_admin_copy boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  if p_admin_copy is null then
    p_admin_copy := exists (select 1 from listing_info_requests
                             where id = p_request_id and chat_id is not null and chat_id <> p_chat_id);
  end if;
  if p_admin_copy then
    update listing_info_requests set admin_message_id = p_message_id where id = p_request_id and status = 'open';
  else
    update listing_info_requests set chat_id = p_chat_id, message_id = p_message_id
     where id = p_request_id and status = 'open';
  end if;
  return jsonb_build_object('ok', found);
end;
$function$;

-- /start <code> from an agent's private chat with the bot links that Telegram account to the agent.
create or replace function public.telegram_link_agent(p_code text, p_chat_id bigint, p_username text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  g agents%rowtype;
  v_user text := case when p_username ~ '^[A-Za-z0-9_]{1,64}$' then p_username end;
begin
  if coalesce(p_code, '') !~ '^[a-z0-9]{12,40}$' or p_chat_id is null or p_chat_id <= 0 then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_code');
  end if;
  select * into g from agents where telegram_link_code = p_code and is_active for update;
  if g.id is null then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_code');
  end if;
  -- one Telegram account per agent
  update agents set telegram_chat_id = null, telegram_username = null, telegram_linked_at = null
   where telegram_chat_id = p_chat_id and id <> g.id;
  update agents set telegram_chat_id = p_chat_id, telegram_username = v_user, telegram_linked_at = now()
   where id = g.id;
  insert into automation_events (agency_id, event_type, severity, source, details)
  values (g.agency_id, 'agent.telegram_linked', 'info', 'n8n', jsonb_build_object('agent_id', g.id));
  return jsonb_build_object('ok', true, 'outcome', 'linked', 'agent_id', g.id, 'agent_name', g.name);
end;
$function$;

-- The admin sends /vipgroup in a Telegram group: missing-information requests then go to that group.
create or replace function public.telegram_set_agency_group(p_chat_id bigint)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_id uuid;
begin
  if p_chat_id is null or p_chat_id >= 0 then
    return jsonb_build_object('ok', false, 'outcome', 'not_a_group');
  end if;
  update agencies set settings = coalesce(settings, '{}'::jsonb) || jsonb_build_object('telegram_group_chat_id', p_chat_id::text)
   where is_site_primary and is_active
  returning id into v_id;
  return jsonb_build_object('ok', v_id is not null, 'outcome', case when v_id is null then 'no_agency' else 'saved' end);
end;
$function$;

-- A reply with the missing facts: finds the request, appends the reply and returns the extraction input
-- (the original WhatsApp messages followed by every reply so far) for the AI.
create or replace function public.listing_info_reply(p_chat_id bigint, p_reply_to_message_id bigint, p_text text,
                                                     p_sender text default 'agent')
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  r        listing_info_requests%rowtype;
  p        properties%rowtype;
  v_text   text := left(btrim(regexp_replace(coalesce(p_text, ''), '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]', ' ', 'g')), 2000);
  v_input  jsonb;
  v_msgs   jsonb;
  v_n      integer;
  v_reply  jsonb;
  v_attempt uuid := gen_random_uuid();
begin
  if char_length(v_text) < 1 or p_chat_id is null then
    return jsonb_build_object('ok', false, 'outcome', 'empty');
  end if;

  if p_reply_to_message_id is not null then
    select * into r from listing_info_requests
     where status = 'open'
       and ((chat_id = p_chat_id and message_id = p_reply_to_message_id)
            or (p_sender = 'admin' and admin_message_id = p_reply_to_message_id))
     order by created_at desc limit 1
     for update;
  end if;
  -- a plain message in an agent's private chat answers that agent's latest open request
  if r.id is null and p_chat_id > 0 then
    select q.* into r from listing_info_requests q
      join agents g on g.id = q.agent_id and g.telegram_chat_id = p_chat_id
     where q.status = 'open'
     order by q.created_at desc limit 1
     for update of q;
  end if;
  if r.id is null then
    return jsonb_build_object('ok', false, 'outcome', 'no_request');
  end if;

  select * into p from properties where id = r.property_id;
  if p.id is null or p.listing_status <> 'draft' then
    update listing_info_requests set status = 'cancelled' where id = r.id;
    return jsonb_build_object('ok', false, 'outcome', 'not_draft', 'slug', p.slug);
  end if;

  v_input := build_extraction_input(p.created_from_session_id) -> 'input';
  v_msgs := coalesce(v_input -> 'messages', '[]'::jsonb);
  v_n := jsonb_array_length(v_msgs);
  for v_reply in select x from jsonb_array_elements(r.replies) x loop
    v_n := v_n + 1;
    v_msgs := v_msgs || jsonb_build_array(jsonb_build_object('seq', v_n, 'sent_at', v_reply ->> 'at', 'sender', 'agent',
                                                             'type', 'text', 'text', v_reply ->> 'text'));
  end loop;
  v_n := v_n + 1;
  v_msgs := v_msgs || jsonb_build_array(jsonb_build_object(
              'seq', v_n, 'sent_at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
              'sender', 'agent', 'type', 'text', 'text', v_text));
  v_input := coalesce(v_input, jsonb_build_object('schema', 'vip-realty.extraction-input.v1', 'channel', 'whatsapp',
                                                  'sender', jsonb_build_object('role', 'agent')))
             || jsonb_build_object('messages', v_msgs, 'message_count', v_n);

  update listing_info_requests
     set replies = replies || jsonb_build_array(jsonb_build_object(
                     'text', v_text, 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
                     'sender', case when p_sender = 'admin' then 'admin' else 'agent' end)),
         attempt_id = v_attempt,
         extraction_input = v_input
   where id = r.id;

  return jsonb_build_object('ok', true, 'outcome', 'reading', 'request_id', r.id, 'attempt_id', v_attempt,
                            'property_id', p.id, 'slug', p.slug, 'extraction_input', v_input);
end;
$function$;

-- Applies the AI reading of the original messages + replies: fills what was unknown (and what the replies
-- correct), then publishes when nothing is missing any more.
create or replace function public.apply_listing_info_extraction(p_request_id uuid, p_attempt_id uuid, p_provider text,
                                                                p_model text, p_prompt_version text, p_raw_output text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  c_fillable constant text[] := array['intent', 'property_type', 'district', 'address', 'price', 'currency',
                                      'price_negotiable', 'price_period', 'area_sqm', 'land_area_sqm', 'rooms',
                                      'bedrooms', 'bathrooms', 'floor', 'total_floors', 'year_built',
                                      'living_area_sqm', 'ceiling_height_m', 'building_type', 'is_new_building',
                                      'has_elevator', 'is_furnished', 'has_appliances', 'is_renovated',
                                      'open_balconies', 'closed_balconies', 'has_garage', 'has_basement',
                                      'has_storage_room'];
  r          listing_info_requests%rowtype;
  p          properties%rowtype;
  n          properties%rowtype;
  v_text     text;
  v_json     jsonb;
  v_val      jsonb;
  v_prop     jsonb;
  v_first_reply integer;
  v_changes  jsonb := '{}'::jsonb;
  v_applied  text[] := '{}';
  v_name     text;
  v_row      jsonb;
  v_edited   jsonb;
  v_from_reply boolean;
  v_title    text;
  v_missing  text[];
  v_review   jsonb;
begin
  select * into r from listing_info_requests where id = p_request_id for update;
  if r.id is null or r.status <> 'open' then
    return jsonb_build_object('ok', false, 'outcome', 'no_request');
  end if;
  if r.attempt_id is distinct from p_attempt_id then
    return jsonb_build_object('ok', false, 'outcome', 'stale_attempt');
  end if;
  select * into p from properties where id = r.property_id for update;
  if p.id is null or p.listing_status <> 'draft' then
    update listing_info_requests set status = 'cancelled' where id = r.id;
    return jsonb_build_object('ok', false, 'outcome', 'not_draft');
  end if;

  update listing_info_requests set last_raw_output = left(p_raw_output, 200000), attempt_id = null where id = r.id;

  v_text := btrim(coalesce(p_raw_output, ''));
  if v_text ~ '^```' then
    v_text := btrim(regexp_replace(regexp_replace(v_text, '^```[a-zA-Z]*', ''), '```$', ''));
  end if;
  begin
    v_json := v_text::jsonb;
  exception when others then
    v_json := null;
  end;
  if v_json is null or jsonb_typeof(v_json -> 'fields') <> 'object' then
    return jsonb_build_object('ok', false, 'outcome', 'unreadable', 'request_id', r.id,
                              'missing', to_jsonb(r.missing_fields),
                              'missing_labels', listing_field_labels_hy(r.missing_fields));
  end if;

  v_val := validate_property_extraction(v_json, r.extraction_input);
  if v_val ->> 'status' = 'invalid' then
    return jsonb_build_object('ok', false, 'outcome', 'unreadable', 'request_id', r.id,
                              'missing', to_jsonb(r.missing_fields),
                              'missing_labels', listing_field_labels_hy(r.missing_fields));
  end if;
  v_prop := property_facts_from_features(coalesce(v_val -> 'property', '{}'::jsonb));

  -- seq numbers of the replies (after the original WhatsApp messages)
  v_first_reply := jsonb_array_length(r.extraction_input -> 'messages') - jsonb_array_length(r.replies) + 1;
  v_row := to_jsonb(p);
  v_edited := coalesce(p.metadata -> 'admin' -> 'edited_fields', '[]'::jsonb);

  foreach v_name in array c_fillable loop
    continue when not v_prop ? v_name or jsonb_typeof(v_prop -> v_name) = 'null';
    v_from_reply := exists (select 1 from jsonb_array_elements(coalesce(v_json -> 'fields' -> v_name -> 'source_messages', '[]'))
                             e where jsonb_typeof(e) = 'number' and (e #>> '{}')::integer >= v_first_reply);
    -- an unknown value is filled; a known one changes only when a reply states it (never over an admin edit)
    if jsonb_typeof(v_row -> v_name) = 'null' or (v_from_reply and not v_edited ? v_name) then
      if v_row -> v_name is distinct from v_prop -> v_name then
        v_changes := v_changes || jsonb_build_object(v_name, v_prop -> v_name);
        v_applied := v_applied || v_name;
      end if;
    end if;
  end loop;
  if v_changes ? 'intent' and v_changes ->> 'intent' = 'buy' then
    v_changes := v_changes || '{"price_period": null}'::jsonb;
  end if;

  if cardinality(v_applied) > 0 then
    n := jsonb_populate_record(p, v_changes);
    v_title := p.title;
    if p.title is null or coalesce(p.metadata -> 'automation' ->> 'title_source', 'generated') like 'generated%' then
      v_title := coalesce(property_draft_title(to_jsonb(n)), p.title);
    end if;
    begin
      update properties
         set intent = n.intent, property_type = n.property_type, district = n.district, address = n.address,
             price = n.price, currency = n.currency, price_negotiable = n.price_negotiable,
             price_period = case when n.intent = 'rent' then n.price_period end,
             area_sqm = n.area_sqm, land_area_sqm = n.land_area_sqm, rooms = n.rooms, bedrooms = n.bedrooms,
             bathrooms = n.bathrooms, floor = n.floor, total_floors = n.total_floors, year_built = n.year_built,
             living_area_sqm = n.living_area_sqm, ceiling_height_m = n.ceiling_height_m, building_type = n.building_type,
             is_new_building = n.is_new_building, has_elevator = n.has_elevator, is_furnished = n.is_furnished,
             has_appliances = n.has_appliances, is_renovated = n.is_renovated, open_balconies = n.open_balconies,
             closed_balconies = n.closed_balconies, has_garage = n.has_garage, has_basement = n.has_basement,
             has_storage_room = n.has_storage_room, title = v_title,
             metadata = jsonb_set(metadata, '{automation}', coalesce(metadata -> 'automation', '{}'::jsonb)
                          || jsonb_build_object('agent_filled_fields',
                               (select coalesce(jsonb_agg(distinct f order by f), '[]'::jsonb)
                                  from (select jsonb_array_elements_text(coalesce(metadata -> 'automation' -> 'agent_filled_fields', '[]'::jsonb)) f
                                        union select unnest(v_applied)) u),
                             'last_agent_reply_at', now()))
       where id = p.id
      returning * into p;
    exception when check_violation or numeric_value_out_of_range then
      return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'request_id', r.id,
                                'missing', to_jsonb(r.missing_fields),
                                'missing_labels', listing_field_labels_hy(r.missing_fields));
    end;
    perform property_event(p, 'property.agent_info_applied', 'info', 'n8n', null,
                           jsonb_build_object('request_id', r.id, 'fields', to_jsonb(v_applied),
                                              'provider', left(p_provider, 60), 'model', left(p_model, 120),
                                              'prompt_version', left(p_prompt_version, 60)));
  end if;

  v_missing := listing_missing_fields(p.id);
  update listing_info_requests set missing_fields = v_missing where id = r.id;

  if cardinality(v_missing) > 0 then
    return jsonb_build_object('ok', true, 'outcome', 'still_missing', 'request_id', r.id, 'slug', p.slug,
                              'applied', to_jsonb(v_applied), 'missing', to_jsonb(v_missing),
                              'missing_labels', listing_field_labels_hy(v_missing), 'title', p.title);
  end if;

  v_review := automation_review_property(p.id, null);
  return v_review || jsonb_build_object('request_id', r.id, 'applied', to_jsonb(v_applied));
end;
$function$;

-- ------------------------------------------------------------------ admin edits of the new facts
create or replace function public.admin_update_property(p_property_id uuid, p_expected_version integer, p_changes jsonb,
                                                        p_actor text default null::text)
returns jsonb
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
declare
  c_text    constant text[] := array['title', 'description', 'city', 'district', 'address'];
  c_code    constant text[] := array['intent', 'property_type', 'currency', 'price_period', 'country', 'building_type'];
  c_numeric constant text[] := array['price', 'area_sqm', 'land_area_sqm', 'living_area_sqm', 'ceiling_height_m'];
  c_small   constant text[] := array['rooms', 'bedrooms', 'bathrooms', 'floor', 'total_floors', 'year_built',
                                     'open_balconies', 'closed_balconies'];
  c_bool    constant text[] := array['price_negotiable', 'is_new_building', 'has_elevator', 'is_furnished',
                                     'has_appliances', 'is_renovated', 'has_garage', 'has_basement', 'has_storage_room'];
  c_limit   constant jsonb := '{"title": 160, "description": 5000, "city": 80, "district": 80, "address": 200}';
  v_actor   text := admin_actor(p_actor);
  p         properties%rowtype;
  n         properties%rowtype;
  v_clean   jsonb := '{}'::jsonb;
  v_features text[];
  k         text;
  v         jsonb;
  s         text;
  v_changed text[] := '{}';
  v_diff    jsonb := '{}'::jsonb;
  v_before  text[] := '{}';
  v_after   text[] := '{}';
  v_new_blockers text[] := '{}';
  v_reset   boolean := false;
  v_constraint text;
begin
  if p_property_id is null or p_changes is null or jsonb_typeof(p_changes) <> 'object' then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_request', 'reason', 'changes_not_object');
  end if;

  -- ---------------------------------------------------------------- whitelist, types, normalisation
  for k, v in select * from jsonb_each(p_changes) loop
    if k = any (c_text) then
      if jsonb_typeof(v) not in ('string', 'null') then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'type');
      end if;
      s := nullif(btrim(replace(v #>> '{}', E'\r\n', E'\n')), '');
      if s ~ (case when k = 'description' then E'[\\x01-\\x08\\x0b\\x0c\\x0e-\\x1f\\x7f]' else '[[:cntrl:]]' end) then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'control_characters');
      end if;
      if char_length(s) > (c_limit ->> k)::int then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'too_long',
                                  'max', (c_limit ->> k)::int);
      end if;
      v_clean := v_clean || jsonb_build_object(k, s);
    elsif k = any (c_code) then
      if jsonb_typeof(v) not in ('string', 'null') then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'type');
      end if;
      s := nullif(btrim(v #>> '{}'), '');
      if k = 'country' then s := upper(s); end if;
      v_clean := v_clean || jsonb_build_object(k, s);
    elsif k = any (c_numeric) or k = any (c_small) then
      if jsonb_typeof(v) not in ('number', 'null') then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'type');
      end if;
      if k = any (c_small) and jsonb_typeof(v) = 'number'
         and ((v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric) or abs((v #>> '{}')::numeric) > 32767) then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'whole_number');
      end if;
      if k = any (c_numeric) and jsonb_typeof(v) = 'number' and abs((v #>> '{}')::numeric) >= 1e13 then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'out_of_range');
      end if;
      v_clean := v_clean || jsonb_build_object(k, v);
    elsif k = any (c_bool) then
      if jsonb_typeof(v) not in ('boolean', 'null') then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'type');
      end if;
      v_clean := v_clean || jsonb_build_object(k, v);
    elsif k = 'features' then
      if jsonb_typeof(v) <> 'array' or exists (select 1 from jsonb_array_elements(v) e where jsonb_typeof(e) <> 'string') then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'type');
      end if;
      select coalesce(array_agg(distinct f order by f), '{}') into v_features
        from (select lower(btrim(e)) f from jsonb_array_elements_text(v) e) x where f <> '';
      if cardinality(v_features) > 30 or exists (select 1 from unnest(v_features) f where f !~ '^[a-z0-9_]{1,40}$') then
        return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', k, 'reason', 'format');
      end if;
    else
      -- ownership, provenance, slug, lifecycle, review, versions, metadata, coordinates, flags: never editable here
      return jsonb_build_object('ok', false, 'outcome', 'invalid_request', 'reason', 'field_not_editable', 'field', k);
    end if;
  end loop;

  select * into p from properties where id = p_property_id for update;
  if p.id is null then
    return jsonb_build_object('ok', false, 'outcome', 'not_found');
  end if;
  if p.agency_id is null then
    return jsonb_build_object('ok', false, 'outcome', 'not_editable', 'reason', 'no_agency');
  end if;
  if p.listing_status not in ('draft', 'published', 'paused') then
    return jsonb_build_object('ok', false, 'outcome', 'invalid_state', 'listing_status', p.listing_status);
  end if;

  n := jsonb_populate_record(p, v_clean);
  if v_features is not null then n.features := v_features; end if;

  select coalesce(array_agg(key order by key), '{}') into v_changed
    from jsonb_each(to_jsonb(n)) x
   where (key in (select jsonb_object_keys(v_clean)) or (key = 'features' and v_features is not null))
     and x.value is distinct from to_jsonb(p) -> key;

  if cardinality(v_changed) = 0 then
    return jsonb_build_object('ok', true, 'outcome', 'unchanged', 'state_version', p.state_version,
                              'listing_status', p.listing_status, 'review_status', p.review_status);
  end if;
  if p_expected_version is distinct from p.state_version then
    return jsonb_build_object('ok', false, 'outcome', 'stale', 'state_version', p.state_version,
                              'listing_status', p.listing_status);
  end if;

  if p.listing_status = 'published' then
    select coalesce(array_agg(b), '{}') into v_before
      from jsonb_array_elements_text(property_publication_check(p.id) -> 'blockers') b where b <> 'already_published';
  end if;
  v_reset := p.listing_status = 'draft' and p.review_status in ('approved', 'rejected');

  select jsonb_object_agg(c, case when c = 'description'
                                  then jsonb_build_object('from_length', char_length(p.description),
                                                          'to_length', char_length(n.description))
                                  else jsonb_build_object('from', to_jsonb(p) -> c, 'to', to_jsonb(n) -> c) end)
    into v_diff from unnest(v_changed) c;

  begin
    update properties
       set title = n.title, description = n.description, intent = n.intent, property_type = n.property_type,
           country = n.country, city = n.city, district = n.district, address = n.address, price = n.price,
           currency = n.currency, price_period = n.price_period, price_negotiable = n.price_negotiable,
           area_sqm = n.area_sqm, land_area_sqm = n.land_area_sqm, rooms = n.rooms, bedrooms = n.bedrooms,
           bathrooms = n.bathrooms, floor = n.floor, total_floors = n.total_floors, year_built = n.year_built,
           features = n.features,
           living_area_sqm = n.living_area_sqm, ceiling_height_m = n.ceiling_height_m, building_type = n.building_type,
           is_new_building = n.is_new_building, has_elevator = n.has_elevator, is_furnished = n.is_furnished,
           has_appliances = n.has_appliances, is_renovated = n.is_renovated, open_balconies = n.open_balconies,
           closed_balconies = n.closed_balconies, has_garage = n.has_garage, has_basement = n.has_basement,
           has_storage_room = n.has_storage_room,
           review_status = case when v_reset then 'pending' else review_status end,
           review_note   = case when v_reset then null else review_note end,
           reviewed_at   = case when v_reset then null else reviewed_at end,
           reviewed_by   = case when v_reset then null else reviewed_by end,
           metadata = jsonb_set(metadata, '{admin}',
                        coalesce(metadata -> 'admin', '{}'::jsonb)
                        || jsonb_build_object('edited_fields',
                             (select coalesce(jsonb_agg(distinct f order by f), '[]'::jsonb)
                                from (select jsonb_array_elements_text(coalesce(metadata -> 'admin' -> 'edited_fields',
                                                                                '[]'::jsonb)) f
                                      union select unnest(v_changed)) u),
                           'last_edited_at', now()))
     where id = p.id
    returning * into n;

    if p.listing_status = 'published' then
      select coalesce(array_agg(b), '{}') into v_after
        from jsonb_array_elements_text(property_publication_check(n.id) -> 'blockers') b where b <> 'already_published';
      select coalesce(array_agg(b), '{}') into v_new_blockers from unnest(v_after) b where not (b = any (v_before));
      if cardinality(v_new_blockers) > 0 then
        raise exception 'publication_blocked' using errcode = 'P0001';
      end if;
    end if;
  exception
    when check_violation or not_null_violation or numeric_value_out_of_range then
      get stacked diagnostics v_constraint = constraint_name;
      return jsonb_build_object('ok', false, 'outcome', 'invalid_value', 'field', admin_constraint_field(v_constraint),
                                'reason', 'constraint', 'constraint', v_constraint);
    when raise_exception then
      return jsonb_build_object('ok', false, 'outcome', 'blocked', 'blockers', to_jsonb(v_new_blockers),
                                'listing_status', p.listing_status, 'state_version', p.state_version);
  end;

  -- the admin supplied the facts the agent was asked for: the request is answered
  if p.listing_status = 'draft' then
    update listing_info_requests set missing_fields = listing_missing_fields(p.id)
     where property_id = p.id and status = 'open';
  end if;

  perform property_event(n, 'property.edited', 'info', 'admin', null,
    jsonb_build_object('actor', v_actor, 'fields', to_jsonb(v_changed), 'changes', v_diff,
                       'listing_status', n.listing_status,
                       'review_reset', case when v_reset then jsonb_build_object('from', p.review_status, 'to', 'pending') end));
  return jsonb_build_object('ok', true, 'outcome', 'updated', 'fields', to_jsonb(v_changed),
                            'state_version', n.state_version, 'listing_status', n.listing_status,
                            'review_status', n.review_status, 'review_reset', v_reset);
end;
$function$;

-- late photos also reach paused listings
create or replace function public.demo_photos_to_attach(p_property_ids uuid[] default null::uuid[], p_limit integer default 30)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_out jsonb;
begin
  perform pg_advisory_xact_lock(hashtext('vip_demo_attach_photos'));

  update whatsapp_media set status_reason = 'demo_inbox', updated_at = now()
   where status_reason = 'demo_attaching' and updated_at < now() - interval '5 minutes';

  if p_property_ids is null then
    insert into demo_listing_claims (message_id, session_id, agency_id, agent_id, claimed_by)
    select m.id, prev.session_id, m.agency_id, prev.agent_id, 'late-photo'
      from whatsapp_messages m
      join whatsapp_media wm on wm.message_id = m.id and wm.status_reason = 'demo_inbox'
      cross join lateral (
        select d.session_id, d.agent_id
          from whatsapp_messages t
          join demo_listing_claims d on d.message_id = t.id
          join submission_sessions s on s.id = d.session_id and s.status = 'completed'
         where t.channel_id = m.channel_id and t.sender_jid = m.sender_jid and t.message_type = 'text'
           and public.listing_text_plausible(t.body)
           and coalesce(t.provider_timestamp, t.received_at) < coalesce(m.provider_timestamp, m.received_at)
           and coalesce(t.provider_timestamp, t.received_at) >= coalesce(m.provider_timestamp, m.received_at) - interval '20 minutes'
         order by coalesce(t.provider_timestamp, t.received_at) desc limit 1) prev
     where m.provider = 'evolution' and m.message_type = 'image' and m.session_id is null
       and m.received_at < now() - interval '5 minutes'
       and m.received_at > now() - interval '6 hours'
       and not exists (select 1 from demo_listing_claims d where d.message_id = m.id)
       and not exists (select 1 from whatsapp_messages t
                        where t.channel_id = m.channel_id and t.sender_jid = m.sender_jid and t.message_type = 'text'
                          and public.listing_text_plausible(t.body)
                          and coalesce(t.provider_timestamp, t.received_at) >= coalesce(m.provider_timestamp, m.received_at)
                          and coalesce(t.provider_timestamp, t.received_at) <= coalesce(m.provider_timestamp, m.received_at) + interval '5 minutes')
    on conflict (message_id) do nothing;
  end if;

  with ready as (
    select wm.id media_id, wm.mime_type, wm.width, wm.height, p.id property_id, p.created_at,
           coalesce(m.provider_timestamp, m.received_at) ts, d.claimed_by
      from whatsapp_media wm
      join whatsapp_messages m on m.id = wm.message_id and m.message_type = 'image'
      join demo_listing_claims d on d.message_id = m.id
      join submission_sessions s on s.id = d.session_id and s.status = 'completed'
      join properties p on p.created_from_session_id = s.id and p.listing_status in ('draft', 'published', 'paused')
     where wm.status_reason = 'demo_inbox'
       and public.demo_media_ext(wm.mime_type) is not null
       and (p_property_ids is null and p.created_at < now() - interval '2 minutes'
            or p.id = any(p_property_ids))
     order by p.id, ts
     limit greatest(1, least(p_limit, 100))
  ), leased as (
    update whatsapp_media wm
       set status_reason = 'demo_attaching', target_property_id = r.property_id, updated_at = now()
      from ready r
     where wm.id = r.media_id
    returning wm.id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'media_id', r.media_id,
           'property_id', r.property_id,
           'inbox_path', 'inbox/' || r.media_id || '.' || public.demo_media_ext(r.mime_type),
           'dest_path', 'properties/' || r.property_id || '/' || r.media_id || '.' || public.demo_media_ext(r.mime_type),
           'late', r.claimed_by = 'late-photo' or r.created_at < now() - interval '2 minutes')
         order by r.property_id, r.ts), '[]'::jsonb)
    into v_out
    from ready r join leased x on x.id = r.media_id;

  return jsonb_build_object('ok', true, 'photos', v_out);
end;
$function$;

-- ------------------------------------------------------------------ views
create or replace view public.published_property_listings
with (security_invoker = true) as
select p.id, p.slug, p.title, p.description, p.intent, p.property_type, p.country, p.city, p.district,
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

create or replace view public.admin_property_review
with (security_invoker = true) as
select p.id, p.slug, p.title, p.listing_status, p.review_status, p.review_note, p.reviewed_at, p.reviewed_by,
       p.state_version, p.intent, p.property_type, p.price, p.currency, p.price_period, p.country, p.city,
       p.district, p.rooms, p.bedrooms, p.bathrooms, p.area_sqm, p.source, p.created_at, p.updated_at,
       p.published_at, p.listing_status_changed_at, p.agency_id, a.name as agency_name, p.agent_id,
       g.name as agent_name, g.is_active as agent_active, p.created_from_session_id, s.status as session_status,
       er.id as extraction_id, er.validation_status as extraction_status, er.created_at as extracted_at,
       coalesce(jsonb_array_length(er.extracted_data -> 'conflicts'), 0) as conflict_count,
       coalesce(jsonb_array_length(er.validation_errors), 0) as issue_count,
       (select count(*) from property_images i where i.property_id = p.id) as image_count,
       coalesce(ms.counts, '{}'::jsonb) as media_counts,
       property_publication_check(p.id) as publication,
       p.land_area_sqm, p.floor, p.total_floors, p.features,
       p.living_area_sqm, p.ceiling_height_m, p.building_type, p.is_new_building, p.has_elevator, p.is_furnished,
       p.has_appliances, p.is_renovated, p.open_balconies, p.closed_balconies, p.has_garage, p.has_basement,
       p.has_storage_room,
       round(p.price * fx.amd_per_unit / nullif(usd.amd_per_unit, 0)) as price_usd,
       case when p.listing_status = 'draft' then listing_missing_fields(p.id) else '{}'::text[] end as missing_fields,
       ir.status as info_request_status, ir.target as info_request_target, ir.created_at as info_requested_at,
       coalesce(jsonb_array_length(ir.replies), 0) as info_reply_count,
       coalesce(p.listing_status = 'draft' and ir.status = 'open', false) as awaiting_agent,
       case when p.open_balconies is null and p.closed_balconies is null then null
            else coalesce(p.open_balconies, 0) + coalesce(p.closed_balconies, 0) > 0 end as has_balcony
  from properties p
  left join agencies a on a.id = p.agency_id
  left join agents g on g.id = p.agent_id
  left join submission_sessions s on s.id = p.created_from_session_id
  left join lateral (select x.* from extraction_results x where x.property_id = p.id
                      order by x.created_at desc limit 1) er on true
  left join lateral (select jsonb_object_agg(t.st, t.n) as counts
                       from (select wm.download_status as st, count(*) as n
                               from whatsapp_media wm join whatsapp_messages m on m.id = wm.message_id
                              where p.created_from_session_id is not null and m.session_id = p.created_from_session_id
                              group by wm.download_status) t) ms on true
  left join currency_rates fx on fx.currency = p.currency
  left join currency_rates usd on usd.currency = 'USD'
  left join lateral (select q.* from listing_info_requests q where q.property_id = p.id
                      order by q.created_at desc limit 1) ir on true;

create or replace view public.admin_agents
with (security_invoker = true) as
select g.id, g.agency_id, a.name as agency_name, a.is_active as agency_active, g.name, g.is_active,
       g.whatsapp_user_id, g.whatsapp_phone, g.phone, g.email, g.created_at, g.updated_at,
       (select count(*) from properties p where p.agent_id = g.id) as listing_count,
       (select count(*) from properties p where p.agent_id = g.id and p.listing_status = 'published') as published_count,
       (select max(m.received_at) from whatsapp_messages m where m.agent_id = g.id) as last_message_at,
       (exists (select 1 from properties p where p.agent_id = g.id)
        or exists (select 1 from submission_sessions s where s.agent_id = g.id)
        or exists (select 1 from whatsapp_messages m where m.agent_id = g.id)) as has_history,
       g.telegram_chat_id is not null as telegram_linked, g.telegram_username, g.telegram_linked_at,
       g.telegram_link_code
  from agents g
  join agencies a on a.id = g.agency_id;

-- ------------------------------------------------------------------ grants
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.set_currency_rates(jsonb, text)',
    'public.listing_required_fields(uuid, text)',
    'public.listing_missing_fields(uuid)',
    'public.listing_field_labels_hy(text[])',
    'public.extraction_draftable(jsonb)',
    'public.property_facts_from_features(jsonb)',
    'public.automation_review_property(uuid, text)',
    'public.listing_info_request_sent(uuid, bigint, bigint, boolean)',
    'public.telegram_link_agent(text, bigint, text)',
    'public.telegram_set_agency_group(bigint)',
    'public.listing_info_reply(bigint, bigint, text, text)',
    'public.apply_listing_info_extraction(uuid, uuid, text, text, text, text)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;
