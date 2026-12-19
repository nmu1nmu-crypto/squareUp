-- The send-push function checks callers against the same shared secret the
-- trigger sends, read straight from Vault, so the secret only has to be set
-- in one place. Service role only.
create or replace function public.push_webhook_secret()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s text;
begin
  select decrypted_secret into s
    from vault.decrypted_secrets where name = 'push_webhook_secret';
  return s;
end;
$$;

revoke all on function public.push_webhook_secret() from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.push_webhook_secret() to service_role;
  end if;
end $$;
