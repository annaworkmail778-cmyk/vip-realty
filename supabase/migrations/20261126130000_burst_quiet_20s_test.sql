-- TEST SETTING (2026-11-26, requested for quick demos): a burst is processed after the agent has been quiet for
-- 20 seconds instead of 2 minutes, so the Telegram card arrives about a minute after the last message.
-- Restore '2 minutes' (20261115090000_whatsapp_listing_bursts.sql) before agents use it for real: with 20 seconds,
-- a photo sent more than 20 s after the text is added later by the late-photo sweep instead of the first card.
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
    message_type text, ts timestamptz, received_at timestamptz, is_listing boolean, burst bigint) on commit drop;
  truncate _burst_items;

  insert into _burst_items
  with items as (
    select m.id, m.channel_id, c.agency_id, ai.agent_id, m.sender_jid, c.group_jid, m.message_type,
           coalesce(m.provider_timestamp, m.received_at) ts, m.received_at,
           (m.message_type = 'text' and public.listing_text_plausible(m.body)) is_listing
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
         sum(brk) over (partition by channel_id, sender_jid order by ts, received_at, id)
    from g;

  -- the oldest burst that contains a listing text and has been quiet for 2 minutes
  select channel_id, sender_jid, burst, min(ts) first_ts
    into b
    from _burst_items
   group by channel_id, sender_jid, burst
  having bool_or(is_listing) and max(ts) < now() - interval '20 seconds' and max(received_at) < now() - interval '20 seconds'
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
