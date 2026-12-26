-- Sales are stored with intent 'buy' (the visitor's side), so the rule from assume_sale_currency never matched.
do $mig$
declare
  v_def text := pg_get_functiondef('public.automation_review_property'::regproc);
  v_old text := 'p.currency is null and p.intent = ''sale'' and';
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'automation_review_property: expected exactly one match';
  end if;
  execute replace(v_def, v_old, 'p.currency is null and p.intent = ''buy'' and');
end $mig$;
