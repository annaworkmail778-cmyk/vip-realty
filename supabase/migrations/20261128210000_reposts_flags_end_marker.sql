-- =============================================================================
-- Real WhatsApp group behaviour (examples from the agency's group, 2026-11-27/28):
--
-- A. Reposts. Agents post the same property again with a new price ("Գինա փոխվել", "Изменения в цене").
--    automation_review_property first looks for the same agent's published or paused listing of the same
--    property (same deal and type, district, rooms, total area within 1 m², floor when both are known). If found,
--    the old listing takes the new price (property.price_updated), the new draft is set aside (rejected, "repost"),
--    and the admin is told — with a button to publish it as a separate listing after all.
-- B. Unusual instructions. The AI now returns "flags": publish restrictions ("Տեղադրել միայն List.am-ում"),
--    price changes and anything it cannot place that may matter. A listing with a restriction or an unclear
--    instruction is never published automatically: the admin gets it in Telegram with Publish / Do not publish.
-- C. End marker. A burst the agent closes with "❗❗❗❗" is processed 5 s later; otherwise after 2 minutes of quiet
--    (the 20-second demo setting of 20261126130000 is retired).
--
-- Rollback: re-apply automation_review_property from 20261128100000, demo_open_next_burst from
-- 20261115090000 (2 minutes) or 20261126130000 (20 s), re-create validate_property_extraction_structure from
-- 20261128100000; drop functions extraction_flags(uuid), find_repost(uuid).
-- =============================================================================

-- B. the extraction may carry "flags" (structure is checked when read, never fatal)
do $$
declare d text;
begin
  d := pg_get_functiondef('public.validate_property_extraction_structure'::regproc);
  if position($q$'languages', 'flags')$q$ in d) = 0 then
    if (length(d) - length(replace(d, $q$('fields', 'conflicts', 'notes', 'languages')$q$, ''))) <> length($q$('fields', 'conflicts', 'notes', 'languages')$q$) then
      raise exception 'validate_property_extraction_structure: top-level key list not found exactly once';
    end if;
    execute replace(d, $q$('fields', 'conflicts', 'notes', 'languages')$q$, $q$('fields', 'conflicts', 'notes', 'languages', 'flags')$q$);
  end if;
end $$;

-- The flags of a property's latest extraction, cleaned: [{type, text}] with type publish_restriction | price_change
-- | status_change | unclear. Read from the stored raw model output.
create or replace function public.extraction_flags(p_property_id uuid)
returns jsonb
language plpgsql
stable
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_raw  text;
  v_json jsonb;
begin
  select raw_output into v_raw from extraction_results where property_id = p_property_id order by created_at desc limit 1;
  v_raw := btrim(coalesce(v_raw, ''));
  if v_raw ~ '^```' then
    v_raw := btrim(regexp_replace(regexp_replace(v_raw, '^```[a-zA-Z]*', ''), '```$', ''));
  end if;
  begin
    v_json := v_raw::jsonb;
  exception when others then
    return '[]'::jsonb;
  end;
  if jsonb_typeof(v_json -> 'flags') <> 'array' then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('type', f ->> 'type', 'text', left(btrim(f ->> 'text'), 300)))
      from (select f from jsonb_array_elements(v_json -> 'flags') f limit 10) x
     where jsonb_typeof(f) = 'object'
       and f ->> 'type' in ('publish_restriction', 'price_change', 'status_change', 'unclear')
       and nullif(btrim(f ->> 'text'), '') is not null), '[]'::jsonb);
end;
$function$;

-- A. The same agent's live listing of the same property, if any.
create or replace function public.find_repost(p_property_id uuid)
returns uuid
language sql
stable
set search_path to 'public', 'pg_temp'
as $function$
  select o.id
    from properties p
    join properties o on o.id <> p.id
                     and o.agency_id = p.agency_id
                     and o.agent_id is not distinct from p.agent_id
                     and o.listing_status in ('published', 'paused')
                     and o.intent = p.intent
                     and o.property_type = p.property_type
                     and o.rooms is not distinct from p.rooms
                     and lower(coalesce(o.district, '')) = lower(coalesce(p.district, ''))
                     and lower(coalesce(o.city, '')) = lower(coalesce(p.city, ''))
                     and (o.floor is null or p.floor is null or o.floor = p.floor)
                     and (o.total_floors is null or p.total_floors is null or o.total_floors = p.total_floors)
                     and ((p.area_sqm is not null and o.area_sqm is not null and abs(o.area_sqm - p.area_sqm) <= 1)
                          or (p.area_sqm is null and o.area_sqm is null and p.land_area_sqm is not null
                              and abs(o.land_area_sqm - p.land_area_sqm) <= 1))
   where p.id = p_property_id and p.agent_id is not null
   order by o.published_at desc nulls last
   limit 1;
$function$;

create or replace function public.automation_review_property(p_property_id uuid, p_correlation_id text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  p          properties%rowtype;
  o          properties%rowtype;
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
  v_flags    jsonb;
  v_hold     jsonb;
  v_old      jsonb;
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

  v_flags := extraction_flags(p.id);

  -- A. a repost of a live listing: the old one takes the new price, the new draft is set aside
  select * into o from properties where id = find_repost(p.id) for update;
  if o.id is not null then
    v_old := jsonb_build_object('price', o.price, 'currency', o.currency, 'price_period', o.price_period);
    if p.price is not null and p.currency is not null
       and (o.price is distinct from p.price or o.currency is distinct from p.currency) then
      update properties
         set price = p.price, currency = p.currency,
             price_period = case when p.intent = 'rent' then coalesce(p.price_period, o.price_period) end,
             price_negotiable = coalesce(p.price_negotiable, o.price_negotiable)
       where id = o.id
      returning * into o;
      perform property_event(o, 'property.price_updated', 'info', 'n8n', v_corr,
                             jsonb_build_object('from', v_old, 'to', jsonb_build_object('price', o.price, 'currency', o.currency),
                                                'repost_property_id', p.id));
    end if;
    update properties
       set review_status = 'rejected', review_note = 'repost of ' || o.slug, reviewed_at = now(), reviewed_by = 'automation',
           metadata = jsonb_set(metadata, '{automation,repost_of}', to_jsonb(o.id::text))
     where id = p.id;
    update listing_info_requests set status = 'cancelled', completed_at = now() where property_id = p.id and status = 'open';
    return jsonb_build_object('ok', true, 'outcome', 'repost', 'property_id', p.id, 'slug', p.slug,
                              'original_id', o.id, 'original_slug', o.slug, 'original_status', o.listing_status,
                              'old_price', v_old, 'new_price', jsonb_build_object('price', o.price, 'currency', o.currency),
                              'price_changed', (v_old ->> 'price')::numeric is distinct from o.price
                                               or v_old ->> 'currency' is distinct from o.currency,
                              'agent_name', g.name, 'flags', v_flags);
  end if;

  v_missing := listing_missing_fields(p.id);

  if cardinality(v_missing) = 0 then
    -- B. an instruction the rules do not cover: the admin decides
    select coalesce(jsonb_agg(f), '[]'::jsonb) into v_hold
      from jsonb_array_elements(v_flags) f where f ->> 'type' in ('publish_restriction', 'status_change', 'unclear');
    if jsonb_array_length(v_hold) > 0 then
      if not exists (select 1 from automation_events where property_id = p.id and event_type = 'property.decision_requested') then
        perform property_event(p, 'property.decision_requested', 'info', 'n8n', v_corr, jsonb_build_object('flags', v_hold));
      end if;
      return jsonb_build_object('ok', true, 'outcome', 'needs_decision', 'flags', v_hold, 'property_id', p.id,
                                'slug', p.slug, 'title', p.title, 'agent_name', g.name);
    end if;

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
                            'replies', jsonb_array_length(v_req.replies), 'flags', v_flags);
end;
$function$;

revoke all on function public.extraction_flags(uuid) from public, anon, authenticated;
revoke all on function public.find_repost(uuid) from public, anon, authenticated;
grant execute on function public.extraction_flags(uuid) to service_role;
grant execute on function public.find_repost(uuid) to service_role;

-- C. end marker + 2 minutes
create or replace function public.demo_open_next_burst(p_worker text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_worker  text := left(nullif(btrim(p_worker), ''), 200);
  b         record;
  l         record;
  v_session uuid;
  v_key     text;
  v_texts   integer;
  v_photos  integer;
begin
  -- one opener at a time (overlapping n8n runs)
  perform pg_advisory_xact_lock(hashtext('vip_demo_open_burst'));

  create temp table if not exists _burst_items (
    id uuid, channel_id uuid, agency_id uuid, agent_id uuid, sender_jid text, group_jid text,
    message_type text, ts timestamptz, received_at timestamptz, is_listing boolean, burst bigint, is_end boolean) on commit drop;
  truncate _burst_items;

  insert into _burst_items
  with items as (
    select m.id, m.channel_id, c.agency_id, ai.agent_id, m.sender_jid, c.group_jid, m.message_type,
           coalesce(m.provider_timestamp, m.received_at) ts, m.received_at,
           (m.message_type = 'text' and public.listing_text_plausible(m.body)) is_listing,
           -- the agents close a listing with "❗❗❗❗": process it right away
           (m.message_type = 'text' and btrim(coalesce(m.body, '')) ~ '^[❗❕‼!️[:space:]]{2,}$') is_end
      from whatsapp_messages m
      join whatsapp_channels c on c.id = m.channel_id and c.provider = 'evolution' and c.is_active
      join agent_identities ai on ai.is_active and ai.provider = 'evolution' and ai.identity = m.sender_jid
                              and ai.agency_id = c.agency_id
      join agents a on a.id = ai.agent_id and a.is_active
     where m.provider = 'evolution'
       and m.conversation_type = 'group'
       and m.group_id = c.group_jid
       and m.agency_id = c.agency_id
       and m.session_id is null
       and m.processing_status = 'ignored'
       and m.received_at > now() - interval '6 hours'
       and not exists (select 1 from demo_listing_claims d where d.message_id = m.id)
       and ((m.message_type = 'text' and nullif(btrim(coalesce(m.body, '')), '') is not null)
            or (m.message_type = 'image' and exists (select 1 from whatsapp_media wm
                                                       where wm.message_id = m.id and wm.status_reason = 'demo_inbox')))
  ), g as (
    select i.*, case when lag(i.ts) over w is null or i.ts - lag(i.ts) over w > interval '5 minutes' then 1 else 0 end brk
      from items i window w as (partition by i.channel_id, i.sender_jid order by i.ts, i.received_at, i.id)
  )
  select id, channel_id, agency_id, agent_id, sender_jid, group_jid, message_type, ts, received_at, is_listing,
         sum(brk) over (partition by channel_id, sender_jid order by ts, received_at, id), is_end
    from g;

  -- the oldest burst that contains a listing text and has been quiet for 2 minutes, or that the agent closed
  -- with "❗❗❗" (5 s later, so the photos sent just before it are in)
  select channel_id, sender_jid, burst, min(ts) first_ts
    into b
    from _burst_items
   group by channel_id, sender_jid, burst
  having bool_or(is_listing)
     and ((max(ts) < now() - interval '2 minutes' and max(received_at) < now() - interval '2 minutes')
          or (bool_or(is_end) and max(received_at) < now() - interval '5 seconds'))
   order by min(ts)
   limit 1;

  if b.channel_id is null then
    return jsonb_build_object('ok', true, 'outcome', 'none');
  end if;

  -- its first listing text
  select * into l from _burst_items
   where channel_id = b.channel_id and sender_jid = b.sender_jid and burst = b.burst and is_listing
   order by ts, received_at, id limit 1;

  v_key := left('demo:evo:' || l.group_jid || ':' || l.sender_jid, 200);
  insert into submission_sessions (agency_id, agent_id, channel, channel_conversation_key, kind,
                                   status, started_at, last_message_at, process_after)
  values (l.agency_id, l.agent_id, 'whatsapp', v_key, 'create', 'open', l.received_at, l.received_at, now())
  returning id into v_session;
  update submission_sessions set status = 'ready', process_after = now() where id = v_session;

  -- every item of the burst whose nearest listing text is this one (ties go to the earlier listing)
  create temp table if not exists _burst_mine (id uuid, message_type text) on commit drop;
  truncate _burst_mine;
  insert into _burst_mine
  select i.id, i.message_type
    from _burst_items i
   where i.channel_id = b.channel_id and i.sender_jid = b.sender_jid and i.burst = b.burst
     and (i.id = l.id or not i.is_listing)
     and (select x.id from _burst_items x
           where x.channel_id = b.channel_id and x.sender_jid = b.sender_jid and x.burst = b.burst and x.is_listing
           order by abs(extract(epoch from (x.ts - i.ts))), x.ts, x.received_at, x.id
           limit 1) = l.id;

  update whatsapp_messages m
     set session_id = v_session, agent_id = l.agent_id, processing_status = 'buffered'
    from _burst_mine t
   where m.id = t.id and t.message_type = 'text';

  insert into demo_listing_claims (message_id, session_id, agency_id, agent_id, claimed_by)
  select t.id, v_session, l.agency_id, l.agent_id, v_worker from _burst_mine t
  on conflict (message_id) do nothing;

  select count(*) filter (where message_type = 'text'), count(*) filter (where message_type = 'image')
    into v_texts, v_photos from _burst_mine;

  insert into automation_events (agency_id, event_type, severity, source, session_id, message_id, details)
  values (l.agency_id, 'demo.listing_promoted', 'info', 'n8n', v_session, l.id,
          jsonb_build_object('mode', 'burst', 'agent_id', l.agent_id, 'texts', v_texts, 'photos', v_photos,
                             'worker', v_worker));

  return jsonb_build_object('ok', true, 'outcome', 'opened', 'session_id', v_session, 'message_id', l.id,
                            'agent_id', l.agent_id, 'texts', v_texts, 'photos', v_photos);
end;
$function$;
