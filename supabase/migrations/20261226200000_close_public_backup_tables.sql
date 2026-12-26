-- Two leftover function backups were readable and writable with the site's public key, and one
-- internal function could be called with it. Nothing public uses them: the website reads views and
-- calls submit_inquiry, and the automation uses the service role, which keeps its access.
alter table public._vip_demo_function_backup enable row level security;
alter table public._vip_demo_media_function_backup enable row level security;
revoke all on public._vip_demo_function_backup, public._vip_demo_media_function_backup from anon, authenticated;

revoke execute on function public.demo_adopt_group_media(uuid) from public, anon, authenticated;
grant execute on function public.demo_adopt_group_media(uuid) to service_role;

-- Harmless today (the underlying table is read-only for them), but a view should not offer writes.
revoke insert, update, delete, truncate, references, trigger on public.public_currency_rates from anon, authenticated;
