-- Agents often write a sale price without a currency ("Գինը՝ 220.000"). For SALES only, the amount tells it apart:
-- 10,000 .. 3,000,000 is US dollars, 20,000,000 and more is drams. Anything else, and every rental, is still asked.
-- The assumption is recorded in metadata.automation.currency_assumed and as an event.
-- Rollback: remove the inserted block from automation_review_property (same replace, reversed).
do $mig$
declare
  v_def text := pg_get_functiondef('public.automation_review_property'::regproc);
  v_old text := E'  v_flags := extraction_flags(p.id);\n';
  v_new text := E'  if p.currency is null and p.intent = ''sale'' and (p.price between 10000 and 3000000 or p.price >= 20000000) then\n'
    || E'    update properties\n'
    || E'       set currency = case when p.price >= 20000000 then ''AMD'' else ''USD'' end,\n'
    || E'           metadata = jsonb_set(metadata, ''{automation,currency_assumed}'', ''true''::jsonb)\n'
    || E'     where id = p.id\n'
    || E'    returning * into p;\n'
    || E'    perform property_event(p, ''property.currency_assumed'', ''info'', ''n8n'', v_corr,\n'
    || E'                           jsonb_build_object(''price'', p.price, ''currency'', p.currency));\n'
    || E'  end if;\n\n';
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'automation_review_property: expected exactly one insertion point';
  end if;
  execute replace(v_def, v_old, v_new || v_old);
end $mig$;
