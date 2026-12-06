-- The agency's decision (2026-12-06): no listing is perfect, so every listing goes on the website at once and the
-- agent is told afterwards what is missing; the agent may answer (Reply in Telegram) and the live listing is completed.
--  * automation_review_property publishes whenever the publication rules allow it (title, deal, type, city, price,
--    currency). Missing required facts no longer hold it back: it opens a request for them and returns
--    'published_incomplete'. Only when a hard fact is missing (price, sale/rent …) does it stay a draft ('needs_info').
--  * An unclear remark (flag "unclear") no longer holds a listing; only a status change (sold, rented …) still asks the admin.
--  * listing_info_reply / apply_listing_info_extraction accept published and paused listings; when nothing is
--    missing any more the request is completed ('completed').
--  * The trigger no longer closes a request when its listing is published; it cancels it when the listing is
--    archived, sold or rented.
-- Rollback: re-apply automation_review_property (20261128210000 + 20261130150000), listing_info_reply,
-- apply_listing_info_extraction (20261128100000) and close_info_requests_off_draft (20261128200000).
do $$
declare
  d text;
  procedure_text text;
begin
  -- automation_review_property ---------------------------------------------------------------------------------
  d := pg_get_functiondef('public.automation_review_property'::regproc);
  if position('published_incomplete' in d) = 0 then
    if (length(d) - length(replace(d, $q$  v_corr     text := left($q$, ''))) <> length($q$  v_corr     text := left($q$)
       or (length(d) - length(replace(d, $q$  -- something is missing: (re)open the request for the agent$q$, ''))) <> length($q$  -- something is missing: (re)open the request for the agent$q$)
       or (length(d) - length(replace(d, $q$'outcome', 'needs_info', 'request_id'$q$, ''))) <> length($q$'outcome', 'needs_info', 'request_id'$q$)
       or (length(d) - length(replace(d, $q$where f ->> 'type' in ('status_change', 'unclear');$q$, ''))) <> length($q$where f ->> 'type' in ('status_change', 'unclear');$q$)
       or (length(d) - length(replace(d, $q$'property_id', p.id, 'state_version', (v_res ->> 'state_version')::integer,$q$, ''))) <> length($q$'property_id', p.id, 'state_version', (v_res ->> 'state_version')::integer,$q$) then
      raise exception 'automation_review_property: expected text not found exactly once';
    end if;
    d := replace(d, $q$  v_corr     text := left($q$, $q$  v_published boolean := false;
  v_corr     text := left($q$);
    d := replace(d, $q$where f ->> 'type' in ('status_change', 'unclear');$q$, $q$where f ->> 'type' = 'status_change';$q$);
    d := replace(d, $q$'property_id', p.id, 'state_version', (v_res ->> 'state_version')::integer,$q$,
                    $q$'property_id', p.id, 'state_version', (v_res ->> 'state_version')::integer, 'flags', v_flags,$q$);
    d := replace(d, $q$  -- something is missing: (re)open the request for the agent$q$, $q$  -- something is missing: publish anyway when the publication rules allow it, then ask for the rest
  if p.title is not null and p.intent is not null and p.property_type is not null and p.city is not null
     and p.price is not null and p.currency is not null
     and not exists (select 1 from jsonb_array_elements(v_flags) f where f ->> 'type' = 'status_change') then
    v_check := property_publication_check(p.id);
    select coalesce(array_agg(b), '{}') into v_blockers
      from jsonb_array_elements_text(v_check -> 'blockers') b where b <> 'not_approved';
    if cardinality(v_blockers) = 0 then
      v_res := admin_review_property(p.id, 'approve', null, p.state_version, 'automation');
      if coalesce((v_res ->> 'ok')::boolean, false) then
        v_res := admin_publish_property(p.id, (v_res ->> 'state_version')::integer, 'automation');
        if coalesce((v_res ->> 'ok')::boolean, false) then
          v_published := true;
        else
          update properties set review_status = 'pending', reviewed_at = null, reviewed_by = null where id = p.id;
        end if;
      end if;
    end if;
  end if;

  -- (re)open the request for the agent$q$);
    d := replace(d, $q$'outcome', 'needs_info', 'request_id'$q$,
                    $q$'outcome', case when v_published then 'published_incomplete' else 'needs_info' end, 'request_id'$q$);
    execute d;
  end if;

  -- listing_info_reply -------------------------------------------------------------------------------------------
  d := pg_get_functiondef('public.listing_info_reply'::regproc);
  if position($q$not in ('draft', 'published', 'paused')$q$ in d) = 0 then
    if (length(d) - length(replace(d, $q$if p.id is null or p.listing_status <> 'draft' then$q$, ''))) <> length($q$if p.id is null or p.listing_status <> 'draft' then$q$) then
      raise exception 'listing_info_reply: expected text not found exactly once';
    end if;
    execute replace(d, $q$if p.id is null or p.listing_status <> 'draft' then$q$,
                       $q$if p.id is null or p.listing_status not in ('draft', 'published', 'paused') then$q$);
  end if;

  -- apply_listing_info_extraction --------------------------------------------------------------------------------
  d := pg_get_functiondef('public.apply_listing_info_extraction'::regproc);
  if position($q$'outcome', 'completed'$q$ in d) = 0 then
    if (length(d) - length(replace(d, $q$if p.id is null or p.listing_status <> 'draft' then$q$, ''))) <> length($q$if p.id is null or p.listing_status <> 'draft' then$q$)
       or (length(d) - length(replace(d, $q$  v_review := automation_review_property(p.id, null);$q$, ''))) <> length($q$  v_review := automation_review_property(p.id, null);$q$) then
      raise exception 'apply_listing_info_extraction: expected text not found exactly once';
    end if;
    d := replace(d, $q$if p.id is null or p.listing_status <> 'draft' then$q$,
                    $q$if p.id is null or p.listing_status not in ('draft', 'published', 'paused') then$q$);
    d := replace(d, $q$  v_review := automation_review_property(p.id, null);$q$, $q$  -- a live listing is simply complete now
  if p.listing_status <> 'draft' then
    update listing_info_requests set status = 'completed', completed_at = now(), missing_fields = '{}' where id = r.id;
    return jsonb_build_object('ok', true, 'outcome', 'completed', 'request_id', r.id, 'slug', p.slug,
                              'applied', to_jsonb(v_applied), 'title', p.title);
  end if;
  v_review := automation_review_property(p.id, null);$q$);
    execute d;
  end if;
end $$;

create or replace function public.close_info_requests_off_draft()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  -- a published or paused listing can still be completed by the agent; archived / sold / rented cannot
  if new.listing_status in ('archived', 'sold', 'rented') and old.listing_status is distinct from new.listing_status then
    update listing_info_requests set status = 'cancelled', completed_at = now()
     where property_id = new.id and status = 'open';
  end if;
  return new;
end;
$function$;
