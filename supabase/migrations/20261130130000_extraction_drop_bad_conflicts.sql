-- A malformed "conflicts" entry (e.g. "the address and the rooms changed" with no new values: one value, or no
-- field) used to reject the whole listing. Now, like any other bad secondary field, the field is set to unknown,
-- its conflict entry is removed and the rest of the listing is kept — the agent is then asked for that fact.
-- Seen with the first real listing, 2026-11-30. Rollback: re-apply validate_property_extraction from
-- 20261117120000_extraction_drop_bad_secondary_fields.sql.
do $$
declare
  d text;
  a1 text := $q$(i ->> 'field' is null
                               or i ->> 'field' = any (c_critical)$q$;
  b1 text := $q$((i ->> 'field' is null and i ->> 'code' <> 'invalid_conflict')
                               or i ->> 'field' = any (c_critical)$q$;
  a2 text := $q$      v_retry := p_output;
$q$;
  b2 text := $q$      v_retry := p_output;
      -- conflict entries of the dropped fields, and malformed ones without a field, go too
      v_retry := jsonb_set(v_retry, '{conflicts}', coalesce((
        select jsonb_agg(c) from jsonb_array_elements(coalesce(v_retry -> 'conflicts', '[]'::jsonb)) c
         where jsonb_typeof(c) = 'object' and c ->> 'field' is not null and not (c ->> 'field' = any (v_soft))), '[]'::jsonb));
$q$;
begin
  d := pg_get_functiondef('public.validate_property_extraction'::regproc);
  if position('conflict entries of the dropped fields' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a1, ''))) <> length(a1) or (length(d) - length(replace(d, a2, ''))) <> length(a2) then
    raise exception 'validate_property_extraction: expected text not found exactly once';
  end if;
  execute replace(replace(d, a1, b1), a2, b2);
end $$;
