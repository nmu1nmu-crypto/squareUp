-- Reporting a person, an expense or a group (App Store guideline 1.2).
--
-- The app calls report_content(). The report is kept here with a copy of
-- what was reported, so later edits or deletes can't hide it, and send-push
-- emails it to squareUp support. Nobody using the app can read reports, not
-- even their own, and the person reported is never told.

create table public.content_reports (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('person', 'expense', 'group')),
  reason text not null check (reason in
    ('harassment', 'offensive', 'scam', 'impersonation', 'spam', 'other')),
  details text check (char_length(details) between 1 and 1000),
  -- Who reported it. Cleared if they delete their account.
  reporter_id uuid references public.profiles (id) on delete set null,
  -- Who it is about: the person, or whoever added the expense or group.
  reported_user_id uuid references public.profiles (id) on delete set null,
  group_id uuid references public.groups (id) on delete set null,
  -- The group_members, expenses or groups row it is about.
  target_id uuid not null,
  snapshot jsonb not null default '{}',
  created_at timestamptz not null default now(),
  -- Set by send-push once support has the email.
  emailed_at timestamptz,
  resolved_at timestamptz
);
create index content_reports_reporter_idx
  on public.content_reports (reporter_id, created_at desc);
create index content_reports_reported_idx
  on public.content_reports (reported_user_id);
create index content_reports_group_idx on public.content_reports (group_id);

-- No policies on purpose: only support (dashboard, service role) reads these.
alter table public.content_reports enable row level security;
revoke all on public.content_reports from anon, authenticated;
grant select, update on public.content_reports to service_role;

create or replace function public.report_content(
  p_kind text,
  p_group uuid,
  p_target uuid,
  p_reason text,
  p_details text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  about uuid;
  snap jsonb;
  rid uuid;
begin
  if me is null then
    raise exception 'Sign in first' using errcode = '28000';
  end if;
  if not public.is_group_member(p_group) then
    raise exception 'Not a member of that group' using errcode = '42501';
  end if;
  -- One person can't flood support.
  if (select count(*) from public.content_reports
      where reporter_id = me and created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many reports today' using errcode = '54000';
  end if;

  if p_kind = 'person' then
    select m.user_id, jsonb_build_object('name', m.display_name)
      into about, snap
      from public.group_members m
      where m.id = p_target and m.group_id = p_group
        and m.user_id is not null and m.user_id <> me;
  elsif p_kind = 'expense' then
    select e.created_by, jsonb_build_object(
        'description', e.description,
        'notes', e.notes,
        'amount_minor', e.amount_minor,
        'currency', e.currency,
        'added_by', (select m.display_name from public.group_members m
                     where m.group_id = e.group_id and m.user_id = e.created_by),
        'receipts', (select count(*) from public.receipts r
                     where r.expense_id = e.id))
      into about, snap
      from public.expenses e
      where e.id = p_target and e.group_id = p_group;
  elsif p_kind = 'group' and p_target = p_group then
    select g.created_by, jsonb_build_object(
        'notes', g.description,
        'image_path', g.image_path)
      into about, snap
      from public.groups g where g.id = p_group;
  end if;
  if snap is null then
    raise exception 'Nothing to report there' using errcode = 'P0002';
  end if;

  snap := snap || jsonb_build_object('group_name',
    (select g.name from public.groups g where g.id = p_group));

  insert into public.content_reports
    (kind, reason, details, reporter_id, reported_user_id, group_id,
     target_id, snapshot)
  values (p_kind, p_reason, nullif(btrim(p_details), ''), me, about, p_group,
          p_target, snap)
  returning id into rid;

  -- Sent after this commits. The report is kept even if the email fails.
  perform public.post_to_send_push(jsonb_build_object('report_id', rid));
end;
$$;
revoke all on function public.report_content(text, uuid, uuid, text, text)
  from public, anon;
grant execute on function public.report_content(text, uuid, uuid, text, text)
  to authenticated;
