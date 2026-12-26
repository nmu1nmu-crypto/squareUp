-- Schema, integrity and row-level-security tests.
-- Run with run_local.sh (plain Postgres + stubs) — every check raises on failure.
\set ON_ERROR_STOP on
set client_min_messages = notice;

create schema test;
grant usage on schema test to anon, authenticated;

create function test.ok(cond boolean, what text) returns void language plpgsql as $$
begin
  if cond is distinct from true then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

create function test.fails(stmt text, what text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    raise notice 'ok (blocked: %): %', sqlerrm, what;
    return;
  end;
  raise exception 'FAILED (was allowed): %', what;
end $$;

create function test.as_user(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  if uid is null then set role anon; else set role authenticated; end if;
end $$;
grant execute on all functions in schema test to anon, authenticated;

-- Shared scratch space for ids, readable by everyone in the test.
create table test.ids (k text primary key, v uuid);
grant all on test.ids to anon, authenticated;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@example.com', '{"full_name":"Alice"}'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@example.com',   '{}'),
  ('00000000-0000-0000-0000-00000000000c', 'carol@example.com', '{"name":"Carol"}'),
  ('00000000-0000-0000-0000-00000000000d', 'dan@example.com',   '{}');

select test.ok((select display_name from public.profiles where id = '00000000-0000-0000-0000-00000000000a') = 'Alice',
  'profile created from sign-up metadata');
select test.ok((select display_name from public.profiles where id = '00000000-0000-0000-0000-00000000000b') = 'bob',
  'profile name falls back to email prefix');

-- ---------------------------------------------------------------- Alice
select test.as_user('00000000-0000-0000-0000-00000000000a');

with g as (insert into public.groups (name) values ('Greece Trip') returning id)
insert into test.ids select 'group', id from g;
select test.ok((select count(*) from public.group_members where group_id = (select v from test.ids where k='group')) = 1,
  'creator is added as a member');
select test.ok((select role::text from public.group_members where user_id = auth.uid()) = 'owner',
  'creator is owner');

insert into test.ids
select 'alice_m', id from public.group_members where user_id = auth.uid();

with p as (
  insert into public.group_members (group_id, display_name)
  values ((select v from test.ids where k='group'), 'Sarah') returning id)
insert into test.ids select 'sarah_m', id from p;

select test.fails($$insert into public.group_members (group_id, user_id, display_name)
  values ((select v from test.ids where k='group'), '00000000-0000-0000-0000-00000000000d', 'Dan')$$,
  'cannot add a real user directly (must use an invite)');

with i as (insert into public.invitations (group_id) values ((select v from test.ids where k='group')) returning id)
insert into test.ids select 'invite', id from i;
with i as (insert into public.invitations (group_id, member_id)
  values ((select v from test.ids where k='group'), (select v from test.ids where k='sarah_m')) returning id)
insert into test.ids select 'sarah_invite', id from i;

-- ---------------------------------------------------------------- Bob (outsider, then joins)
select test.as_user('00000000-0000-0000-0000-00000000000b');
select test.ok((select count(*) from public.groups) = 0, 'outsider sees no groups');
select test.ok((select count(*) from public.group_members) = 0, 'outsider sees no members');
select test.ok((select count(*) from public.invitations) = 0, 'outsider cannot list invite tokens');
select test.ok((select count(*) from public.profiles) = 1, 'outsider sees only own profile');
select test.fails($$insert into public.group_members (group_id, display_name)
  values ((select v from test.ids where k='group'), 'Sneaky')$$, 'outsider cannot add members');

reset role;
select set_config('test.token', (select token from public.invitations where id = (select v from test.ids where k='invite')), false);
select set_config('test.sarah_token', (select token from public.invitations where id = (select v from test.ids where k='sarah_invite')), false);
select test.as_user('00000000-0000-0000-0000-00000000000b');

select test.ok((select group_name from public.preview_invitation(current_setting('test.token'))) = 'Greece Trip',
  'invite preview shows the group name');
insert into test.ids select 'bob_m', public.accept_invitation(current_setting('test.token'));
select test.ok((select count(*) from public.groups) = 1, 'after accepting, bob sees the group');
select test.ok(public.accept_invitation(current_setting('test.token')) = (select v from test.ids where k='bob_m'),
  'accepting twice is harmless');
select test.ok((select count(*) from public.profiles) = 2, 'bob now sees alice''s profile');

select test.fails($$update public.group_members set user_id = auth.uid()
  where id = (select v from test.ids where k='sarah_m')$$, 'cannot claim a placeholder by editing it');
select test.fails($$update public.group_members set role = 'owner'
  where id = (select v from test.ids where k='bob_m')$$, 'cannot promote yourself to owner');

-- ---------------------------------------------------------------- Expenses
select test.as_user('00000000-0000-0000-0000-00000000000a');

-- £30 dinner paid by Alice, split equally between Alice, Bob and Sarah.
insert into test.ids select 'dinner', public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Dinner', 'category_id', 'food',
  'currency', 'gbp', 'amount_minor', 3000, 'split_method', 'equal',
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 3000)),
  'splits', jsonb_build_array(
    jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 1000),
    jsonb_build_object('member_id', (select v from test.ids where k='bob_m'),   'owed_minor', 1000),
    jsonb_build_object('member_id', (select v from test.ids where k='sarah_m'), 'owed_minor', 1000))));

-- €10 taxi paid by Bob, split between Alice and Bob with the 1p rounding rule.
select public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Taxi', 'currency', 'EUR', 'amount_minor', 1001,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='bob_m'), 'amount_minor', 1001)),
  'splits', jsonb_build_array(
    jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 501),
    jsonb_build_object('member_id', (select v from test.ids where k='bob_m'),   'owed_minor', 500))));

select test.fails($$select public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Bad maths', 'currency', 'GBP', 'amount_minor', 1000,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 1000)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='bob_m'), 'owed_minor', 999))))$$,
  'shares that do not add up are rejected');

select test.fails($$select public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Floaty', 'currency', 'GBP', 'amount_minor', 10.5,
  'payers', '[]'::jsonb, 'splits', '[]'::jsonb))$$,
  'fractional pence are rejected');

select test.ok((select balance_minor from public.member_balances
  where member_id = (select v from test.ids where k='alice_m') and currency = 'GBP') = 2000, 'alice is owed £20');
select test.ok((select balance_minor from public.member_balances
  where member_id = (select v from test.ids where k='alice_m') and currency = 'EUR') = -501, 'alice owes €5.01 (separate currency)');
select test.ok((select sum(balance_minor) from public.member_balances where currency = 'GBP') = 0, 'GBP balances sum to zero');

-- Edit: dinner was actually £33.
select public.save_expense(jsonb_build_object(
  'id', (select v from test.ids where k='dinner'),
  'description', 'Dinner', 'amount_minor', 3300,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 3300)),
  'splits', jsonb_build_array(
    jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 1100),
    jsonb_build_object('member_id', (select v from test.ids where k='bob_m'),   'owed_minor', 1100),
    jsonb_build_object('member_id', (select v from test.ids where k='sarah_m'), 'owed_minor', 1100))));
select test.ok((select balance_minor from public.member_balances
  where member_id = (select v from test.ids where k='alice_m') and currency = 'GBP') = 2200, 'edit updates balances');

select test.fails($$update public.expenses set currency = 'USD' where id = (select v from test.ids where k='dinner')$$,
  'currency of an expense cannot change');
select test.fails($$delete from public.expenses where id = (select v from test.ids where k='dinner')$$,
  'expenses cannot be hard-deleted');

-- Delete (soft): only the person who added the expense can delete it.
insert into test.ids select 'taxi', public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Taxi', 'currency', 'GBP', 'amount_minor', 1000, 'split_method', 'equal',
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 1000)),
  'splits', jsonb_build_array(
    jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 500),
    jsonb_build_object('member_id', (select v from test.ids where k='bob_m'),   'owed_minor', 500))));
select test.ok((select balance_minor from public.member_balances
  where member_id = (select v from test.ids where k='alice_m') and currency = 'GBP') = 2700, 'taxi counts while live');
select test.as_user('00000000-0000-0000-0000-00000000000b');
select test.fails($$update public.expenses set deleted_at = now() where id = (select v from test.ids where k='taxi')$$,
  'only the creator can delete an expense');
select test.as_user('00000000-0000-0000-0000-00000000000a');
update public.expenses set deleted_at = now(), deleted_note = 'Added twice' where id = (select v from test.ids where k='taxi');
select test.ok((select deleted_by from public.expenses where id = (select v from test.ids where k='taxi'))
  = '00000000-0000-0000-0000-00000000000a', 'deleted_by records who deleted it');
select test.ok((select balance_minor from public.member_balances
  where member_id = (select v from test.ids where k='alice_m') and currency = 'GBP') = 2200, 'a deleted expense no longer counts');
select test.ok((select count(*) from public.activity where kind = 'expense_deleted'
  and expense_id = (select v from test.ids where k='taxi')) = 1, 'deleting is logged in activity');
select test.fails($$update public.expenses set description = 'Cab' where id = (select v from test.ids where k='taxi')$$,
  'a deleted expense cannot be edited');
select test.fails($$update public.expenses set deleted_by = auth.uid() where id = (select v from test.ids where k='dinner')$$,
  'deleted_by cannot be set by hand');
select test.ok((select deleted_note from public.expenses where id = (select v from test.ids where k='taxi'))
  = 'Added twice', 'the delete note is kept');
select test.fails($$update public.expenses set deleted_note = 'x' where id = (select v from test.ids where k='dinner')$$,
  'a live expense cannot get a delete note');

-- ---------------------------------------------------------------- Settle up
select test.as_user('00000000-0000-0000-0000-00000000000b');
insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor)
values ((select v from test.ids where k='group'), (select v from test.ids where k='bob_m'),
        (select v from test.ids where k='alice_m'), 'GBP', 1100);
select test.ok((select balance_minor from public.member_balances
  where member_id = (select v from test.ids where k='bob_m') and currency = 'GBP') = 0, 'bob is settled after paying');
select test.fails($$insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor)
  values ((select v from test.ids where k='group'), (select v from test.ids where k='bob_m'),
          (select v from test.ids where k='bob_m'), 'GBP', 100)$$, 'cannot pay yourself');

-- ---------------------------------------------------------------- Carol (outsider)
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.expenses) = 0, 'outsider sees no expenses');
select test.ok((select count(*) from public.expense_splits) = 0, 'outsider sees no splits');
select test.ok((select count(*) from public.member_balances) = 0, 'outsider sees no balances');
select test.ok((select count(*) from public.activity) = 0, 'outsider sees no activity');
select test.fails($$insert into public.expenses (group_id, description, currency, amount_minor)
  values ((select v from test.ids where k='group'), 'Hack', 'GBP', 100)$$, 'outsider cannot add expenses');
select test.fails($$insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor)
  values ((select v from test.ids where k='group'), (select v from test.ids where k='sarah_m'),
          (select v from test.ids where k='alice_m'), 'GBP', 100)$$, 'outsider cannot record payments');
update public.groups set name = 'Pwned';
reset role;
select test.ok((select name from public.groups) = 'Greece Trip', 'outsider could not rename the group');

-- Claiming a spot: who an invite could be, and per-person links.
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.invite_placeholders(current_setting('test.token'))
  where member_id = (select v from test.ids where k='sarah_m')) = 1,
  'someone opening the group link can pick Sarah');
select test.ok((select count(*) from public.invite_placeholders(current_setting('test.token'))
  where member_id = (select v from test.ids where k='bob_m')) = 0,
  'people who already joined are not offered');
select test.ok((select count(*) from public.invite_placeholders('nope')) = 0, 'unknown invite offers nobody');
select test.fails($$select public.member_invite_link((select v from test.ids where k='sarah_m'))$$,
  'an outsider cannot make a link for Sarah');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok(public.member_invite_link((select v from test.ids where k='sarah_m'))
  = public.member_invite_link((select v from test.ids where k='sarah_m')), 'Sarah''s link is reused');
select test.ok((select count(*) from public.invite_placeholders(
  public.member_invite_link((select v from test.ids where k='sarah_m')))) = 1,
  'a per-person link offers only that person');
select test.fails($$select public.member_invite_link((select v from test.ids where k='bob_m'))$$,
  'no per-person link for someone who already joined');
select test.as_user(null);
select test.fails($$select * from public.invite_placeholders(current_setting('test.token'))$$,
  'signed-out callers see no names');

-- Carol is Sarah: claims the placeholder via Sarah's personal invite.
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok(public.accept_invitation(current_setting('test.sarah_token')) = (select v from test.ids where k='sarah_m'),
  'carol claims the Sarah placeholder');
select test.ok((select balance_minor from public.member_balances
  where member_id = (select v from test.ids where k='sarah_m') and currency = 'GBP') = -1100,
  'claimed placeholder keeps its history (owes £11)');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.fails($$select public.accept_invitation(current_setting('test.sarah_token'))$$,
  'a placeholder invite is single-use');
reset role;
select test.ok((select display_name from public.group_members
  where id = (select v from test.ids where k='sarah_m')) = 'Carol',
  'the claimed spot now shows the joiner''s profile name');
update public.profiles set display_name = 'Carol Jones' where id = '00000000-0000-0000-0000-00000000000c';
select test.ok((select display_name from public.group_members
  where id = (select v from test.ids where k='sarah_m')) = 'Carol Jones',
  'renaming your profile renames you in your groups');

-- ---------------------------------------------------------------- Storage
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into storage.objects (bucket_id, name)
values ('receipts', (select v from test.ids where k='group')::text || '/x/receipt.jpg');
select test.ok(true, 'member can upload a receipt');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.ok((select count(*) from storage.objects) = 0, 'outsider cannot see receipts');
select test.fails($$insert into storage.objects (bucket_id, name)
  values ('receipts', (select v from test.ids where k='group')::text || '/x/evil.jpg')$$,
  'outsider cannot upload into a group folder');

-- ---------------------------------------------------------------- Anonymous
select test.as_user(null);
select test.fails($$select * from public.groups$$, 'anonymous users cannot read tables');
select test.ok((select count(*) from public.preview_invitation('not-a-real-token')) = 0, 'bad token previews nothing');

-- ---------------------------------------------------------------- Activity + leaving
select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok((select count(*) from public.activity where kind = 'expense_added') = 3, 'feed records added expenses');
select test.ok((select count(*) from public.activity where kind = 'payment_added') = 1, 'feed records payments');
select test.ok((select count(*) from public.activity where kind = 'placeholder_claimed') = 1, 'feed records claims');

select test.as_user('00000000-0000-0000-0000-00000000000b');
select public.leave_group((select v from test.ids where k='group'));
select test.ok((select count(*) from public.groups) = 0, 'after leaving, bob no longer sees the group');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok((select count(*) from public.member_balances
  where member_id = (select v from test.ids where k='bob_m')) = 2, 'bob''s history stays in the group');

reset role;

-- ---------------------------------------------------------------- Settle currency + rates
reset role;
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000e', 'erin@example.com', '{"settle_currency":"PKR"}'),
  ('00000000-0000-0000-0000-00000000000f', 'finn@example.com', '{"settle_currency":"nonsense"}');
select test.ok((select settle_currency from public.profiles where id = '00000000-0000-0000-0000-00000000000e') = 'PKR',
  'settle currency taken from sign-up');
select test.ok((select settle_currency from public.profiles where id = '00000000-0000-0000-0000-00000000000f') = 'GBP',
  'bad settle currency falls back to GBP');

select test.as_user('00000000-0000-0000-0000-00000000000a');
update public.profiles set settle_currency = 'EUR', settle_currency_auto = false where id = auth.uid();
select test.ok((select settle_currency from public.profiles where id = auth.uid()) = 'EUR', 'user can change settle currency');
select test.fails($$update public.profiles set settle_currency = 'euros' where id = auth.uid()$$, 'settle currency must be a currency code');
select test.ok((select count(*) from public.exchange_rates) >= 1, 'signed-in users can read rates');
select test.fails($$insert into public.exchange_rates (currency, per_usd, rate_date) values ('GBP', 0.8, current_date)$$,
  'users cannot write rates');
select test.as_user(null);
select test.fails($$select * from public.exchange_rates$$, 'anonymous users cannot read rates');
reset role;

-- ---------------------------------------------------------------- Archive
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.group_archives (group_id) values ((select v from test.ids where k='group'));
select test.ok((select count(*) from public.group_archives) = 1, 'member can archive a group for themselves');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.group_archives) = 0, 'archiving is personal: others don''t see it');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.fails($$insert into public.group_archives (group_id) values ((select v from test.ids where k='group'))$$,
  'outsider cannot archive a group they are not in');
select test.fails($$insert into public.group_archives (user_id, group_id)
  values ('00000000-0000-0000-0000-00000000000a', (select v from test.ids where k='group'))$$,
  'cannot archive for someone else');
select test.as_user('00000000-0000-0000-0000-00000000000a');
delete from public.group_archives where group_id = (select v from test.ids where k='group');
select test.ok((select count(*) from public.group_archives) = 0, 'member can unarchive');

-- ---------------------------------------------------------------- Account fields
update public.profiles set phone = '+447700900123', time_zone = 'Europe/London', language = 'es' where id = auth.uid();
select test.ok((select phone from public.profiles where id = auth.uid()) = '+447700900123', 'user can set a phone number');
select test.fails($$update public.profiles set phone = '07700 900123' where id = auth.uid()$$,
  'phone must be in international format');
select test.fails($$update public.profiles set language = 'English' where id = auth.uid()$$,
  'language must be a language code');

-- ---------------------------------------------------------------- Blocklist
-- Alice and Carol share the group; Dave is a stranger.
insert into public.user_blocks (blocked_id, blocked_name) values ('00000000-0000-0000-0000-00000000000c', 'Carol');
select test.ok((select count(*) from public.user_blocks) = 1, 'member can block someone in a shared group');
select test.ok(public.is_blocked_between('00000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-00000000000a'),
  'block check works both ways');
select test.fails($$insert into public.user_blocks (blocked_id, blocked_name)
  values ('00000000-0000-0000-0000-00000000000d', 'Dave')$$, 'cannot block a stranger by guessing their id');
select test.fails($$insert into public.user_blocks (blocked_id, blocked_name)
  values (auth.uid(), 'Me')$$, 'cannot block yourself');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.user_blocks) = 0, 'blocked person cannot see the block');
select test.as_user('00000000-0000-0000-0000-00000000000a');
delete from public.user_blocks where blocked_id = '00000000-0000-0000-0000-00000000000c';
select test.ok((select count(*) from public.user_blocks) = 0, 'user can unblock');
reset role;

-- ---------------------------------------------------------------- Group dates + invite link
select test.as_user('00000000-0000-0000-0000-00000000000a');
update public.groups set start_date = '2026-04-10', end_date = '2026-04-13'
  where id = (select v from test.ids where k='group');
select test.ok((select end_date from public.groups) = '2026-04-13', 'member can set group dates');
select test.fails($$update public.groups set start_date = '2026-04-10', end_date = '2026-04-01'
  where id = (select v from test.ids where k='group')$$, 'end date cannot be before start date');
select set_config('test.link1', public.group_invite_link((select v from test.ids where k='group')), false);
select test.ok(public.group_invite_link((select v from test.ids where k='group')) = current_setting('test.link1'),
  'the group link stays the same until changed');
select set_config('test.link2', public.group_invite_link((select v from test.ids where k='group'), true), false);
select test.ok(current_setting('test.link2') <> current_setting('test.link1'), 'change link makes a new one');
select test.ok((select count(*) from public.preview_invitation(current_setting('test.link1'))) = 0,
  'the old link stops working');
select test.ok((select count(*) from public.preview_invitation(current_setting('test.link2'))) = 1,
  'the new link works');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.fails($$select public.group_invite_link((select v from test.ids where k='group'))$$,
  'outsider cannot get a group''s link');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.ok(public.accept_invitation(current_setting('test.link2')) is not null, 'anyone with the link can join');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok(public.group_invite_link((select v from test.ids where k='group')) = current_setting('test.link2'),
  'a group link can be used more than once');
reset role;

-- ---------------------------------------------------------------- Push devices
select test.as_user('00000000-0000-0000-0000-00000000000a');
select public.register_push_device('token-phone-1234567890', 'ios');
select test.ok((select count(*) from public.push_devices) = 1, 'user can register a phone for push');
select test.fails($$insert into public.push_devices (token, platform) values ('direct-insert-123', 'ios')$$,
  'devices are only added through register_push_device');
select test.fails($$select public.register_push_device('token-bad-platform-1', 'windows')$$,
  'only ios and android devices');
select test.as_user('00000000-0000-0000-0000-00000000000b');
select test.ok((select count(*) from public.push_devices) = 0, 'cannot see someone else''s phones');
select public.register_push_device('token-phone-1234567890', 'ios');
select test.ok((select count(*) from public.push_devices) = 1, 'a phone moves to whoever signs in on it');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok((select count(*) from public.push_devices) = 0, 'previous owner no longer gets that phone''s pushes');
select test.as_user(null);
select test.fails($$select public.register_push_device('token-anon-123456789', 'ios')$$,
  'signed-out callers cannot register devices');
reset role;

-- ---------------------------------------------------------------- Unread markers
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select unread from public.group_unread where group_id = (select v from test.ids where k='group')) > 0,
  'others'' activity counts as unread');
select public.mark_group_read((select v from test.ids where k='group'));
select test.ok(not exists (select 1 from public.group_unread where group_id = (select v from test.ids where k='group')),
  'marking a group read clears its unread count');
select test.as_user('00000000-0000-0000-0000-00000000000b');
select test.ok((select count(*) from public.activity_reads) = 0, 'cannot see other people''s read markers');
reset role;
select set_config('request.jwt.claim.sub', '', false);
insert into test.ids values ('lonely_group', gen_random_uuid());
insert into public.groups (id, name) values ((select v from test.ids where k='lonely_group'), 'Not Dan''s');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.fails($$select public.mark_group_read((select v from test.ids where k='lonely_group'))$$,
  'cannot mark a group you are not in as read');
reset role;

-- ---------------------------------------------------------------- Concurrent edits
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into test.ids select 'edit_me', public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Taxi', 'currency', 'GBP', 'amount_minor', 2000,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 2000)),
  'splits', jsonb_build_array(
    jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 1000),
    jsonb_build_object('member_id', (select v from test.ids where k='sarah_m'),   'owed_minor', 1000))));
select test.ok((select version from public.expenses where id = (select v from test.ids where k='edit_me')) = 1,
  'new expense starts at version 1');
select public.save_expense(jsonb_build_object(
  'id', (select v from test.ids where k='edit_me'), 'version', 1,
  'group_id', (select v from test.ids where k='group'),
  'description', 'Taxi home', 'currency', 'GBP', 'amount_minor', 2000,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 2000)),
  'splits', jsonb_build_array(
    jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 1000),
    jsonb_build_object('member_id', (select v from test.ids where k='sarah_m'),   'owed_minor', 1000))));
select test.ok((select version from public.expenses where id = (select v from test.ids where k='edit_me')) = 2,
  'editing bumps the version');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.fails($$select public.save_expense(jsonb_build_object(
  'id', (select v from test.ids where k='edit_me'), 'version', 1,
  'group_id', (select v from test.ids where k='group'),
  'description', 'Stale taxi', 'currency', 'GBP', 'amount_minor', 2000,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='sarah_m'), 'amount_minor', 2000)),
  'splits', jsonb_build_array(
    jsonb_build_object('member_id', (select v from test.ids where k='sarah_m'), 'owed_minor', 2000))))$$,
  'an edit from an out-of-date copy is refused');
select test.ok((select description from public.expenses where id = (select v from test.ids where k='edit_me')) = 'Taxi home',
  'the newer edit is kept');
reset role;

-- ---------------------------------------------------------------- Email invites
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.invitations (group_id, invited_email)
  values ((select v from test.ids where k='group'), 'Bob@Example.com');
select test.fails($$insert into public.invitations (group_id, invited_email)
  values ((select v from test.ids where k='group'), 'not-an-email')$$, 'invite email must look like an email');
select public.group_invite_link((select v from test.ids where k='group'), true);
select test.as_user('00000000-0000-0000-0000-00000000000b');
select test.ok((select count(*) from public.my_pending_invitations()) = 1,
  'an emailed invite shows up for that email, ignoring case');
select test.ok((select group_name from public.my_pending_invitations()) = 'Greece Trip', 'pending invite names the group');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.ok((select count(*) from public.my_pending_invitations()) = 0,
  'members already in the group, or other emails, see no pending invite');
select test.as_user(null);
select test.fails($$select * from public.my_pending_invitations()$$, 'signed-out callers cannot list invites');
reset role;

-- ---------------------------------------------------------------- Cross-currency payments
select test.as_user('00000000-0000-0000-0000-00000000000c');
insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor,
                             paid_currency, paid_amount_minor, fx_rate)
values ((select v from test.ids where k='group'), (select v from test.ids where k='sarah_m'),
        (select v from test.ids where k='alice_m'), 'EUR', 1200, 'GBP', 1020, 0.85);
select test.ok((select paid_amount_minor from public.payments where paid_currency = 'GBP') = 1020,
  'a payment can record what was actually paid in another currency');
select test.fails($$insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor, paid_currency)
  values ((select v from test.ids where k='group'), (select v from test.ids where k='sarah_m'),
          (select v from test.ids where k='alice_m'), 'EUR', 100, 'GBP')$$,
  'paid currency, amount and rate go together');
reset role;

-- ---------------------------------------------------------------- Padel bookings
select test.as_user('00000000-0000-0000-0000-00000000000a');
with g as (insert into public.groups (name, kind) values ('Sunday Padel', 'padel') returning id)
insert into test.ids select 'padel', id from g;
insert into test.ids
select 'padel_alice', id from public.group_members
where group_id = (select v from test.ids where k='padel') and user_id = auth.uid();
insert into test.ids select 'court', public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='padel'),
  'description', 'Court booking', 'currency', 'GBP', 'amount_minor', 3000,
  'venue_name', 'Rocket Padel Battersea', 'venue_address', 'Battersea, London',
  'venue_lat', 51.4769, 'venue_lng', -0.1488,
  'booking_date', '2027-12-20', 'booking_start', '10:30', 'booking_end', '12:30',
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='padel_alice'), 'amount_minor', 3000)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='padel_alice'), 'owed_minor', 3000))));
select test.ok((select venue_name = 'Rocket Padel Battersea' and booking_date = '2027-12-20'
                       and booking_start = '10:30' and booking_end = '12:30'
                from public.expenses where id = (select v from test.ids where k='court')),
  'a booking keeps its venue and time slot');
select public.save_expense(jsonb_build_object(
  'id', (select v from test.ids where k='court'),
  'description', 'Court booking', 'amount_minor', 3000, 'venue_name', '  ',
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='padel_alice'), 'amount_minor', 3000)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='padel_alice'), 'owed_minor', 3000))));
select test.ok((select venue_name is null and booking_date is null
                from public.expenses where id = (select v from test.ids where k='court')),
  'editing without booking fields clears them (blank venue counts as none)');
select test.fails($$update public.expenses set venue_name = 'Club', venue_lat = 51.5
  where id = (select v from test.ids where k='court')$$, 'a map pin needs both coordinates');
select test.fails($$update public.expenses set booking_date = '2027-12-20', booking_start = '10:30'
  where id = (select v from test.ids where k='court')$$, 'a time slot needs a start and an end');
select test.fails($$update public.expenses set booking_start = '10:30', booking_end = '12:00'
  where id = (select v from test.ids where k='court')$$, 'a time slot needs a date');
update public.expenses set venue_name = 'Padel Social Club'
  where id = (select v from test.ids where k='court');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.ok((select count(*) from public.expenses where venue_name is not null) = 0,
  'outsiders cannot see booking venues');
update public.expenses set venue_name = 'Pwned' where id = (select v from test.ids where k='court');
reset role;
select test.ok((select venue_name from public.expenses where id = (select v from test.ids where k='court'))
  = 'Padel Social Club', 'outsiders cannot change a booking venue');

-- ---------------------------------------------------------------- Push notifications
select test.as_user('00000000-0000-0000-0000-00000000000c');
select public.register_push_device('token-carol-1234567890', 'ios');
reset role;
select set_config('request.jwt.claim.sub', '', false);
delete from net.sent;
-- Not set up yet (no Vault secrets): saving still works, nothing is sent.
select test.as_user('00000000-0000-0000-0000-00000000000a');
select public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Water', 'currency', 'GBP', 'amount_minor', 300,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 300)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 300))));
reset role;
select test.ok((select count(*) from net.sent) = 0, 'no push is queued until push is set up');

insert into vault.decrypted_secrets values
  ('push_function_url', 'https://example.supabase.co/functions/v1/send-push'),
  ('push_webhook_secret', 's3cret');
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into test.ids select 'snacks', public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Snacks', 'currency', 'GBP', 'amount_minor', 450,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 450)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 450))));
insert into public.group_members (group_id, display_name)
  values ((select v from test.ids where k='group'), 'Placeholder Pete');
reset role;
select test.ok((select count(*) from net.sent) = 1, 'adding an expense queues one push (a new placeholder does not)');
select test.ok((select headers ->> 'x-push-secret' from net.sent) = 's3cret'
  and (select url from net.sent) like '%/send-push', 'the push call carries the Vault secret');
select set_config('test.push_activity', (select body ->> 'activity_id' from net.sent), false);

select test.ok((select count(*) from public.push_targets(current_setting('test.push_activity')::bigint)) = 1,
  'only the other member''s phone is a target (not the person who added it)');
select test.ok((select actor_name = 'Alice' and kind = 'expense_added' and token = 'token-carol-1234567890'
                       and summary ->> 'description' = 'Snacks' and badge > 0
                from public.push_targets(current_setting('test.push_activity')::bigint)),
  'push target says who did what, with an unread count for the badge');

update public.profiles set notify_expenses = false where id = '00000000-0000-0000-0000-00000000000c';
select test.ok((select count(*) from public.push_targets(current_setting('test.push_activity')::bigint)) = 0,
  'turning off expense notifications stops the push');
update public.profiles set notify_expenses = true where id = '00000000-0000-0000-0000-00000000000c';

select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.fails($$select * from public.push_targets(1)$$, 'app users cannot read push targets');
select test.fails($$select public.unread_notification_count('00000000-0000-0000-0000-00000000000a')$$,
  'app users cannot read someone else''s unread count');
select test.fails($$select public.forget_push_device('token-carol-1234567890')$$,
  'app users cannot remove phones through the push cleanup');
select public.mark_group_read((select v from test.ids where k='group'));
reset role;
select test.ok(public.unread_notification_count('00000000-0000-0000-0000-00000000000c') = 0,
  'clearing the bell zeroes the badge count');

-- A fix run straight on the database (no one signed in) stays quiet.
select set_config('test.sent_before', (select count(*) from net.sent)::text, false);
select set_config('request.jwt.claim.sub', '', false);
update public.expenses set category_id = category_id
  where id = (select v from test.ids where k='snacks')::uuid;
select test.ok((select count(*) from net.sent) = current_setting('test.sent_before')::bigint,
  'a system change queues no push');
select test.ok(public.unread_notification_count('00000000-0000-0000-0000-00000000000c') = 0,
  'a system change does not raise the badge');
select test.ok((select count(*) from public.push_targets(
    (select max(id) from public.activity where actor_id is null))) = 0,
  'a system change has no push targets');
select test.ok((select count(*) from public.push_devices_for(
    array['00000000-0000-0000-0000-00000000000c']::uuid[])) >= 1,
  'push_devices_for lists a person''s phones');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.fails($$select * from public.push_devices_for(array[auth.uid()])$$,
  'app users cannot list phones');
reset role;

-- Clearing notifications: one at a time, or all; only your own.
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into test.ids select 'water2', public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Water again', 'currency', 'GBP', 'amount_minor', 300,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 300)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 300))));
reset role;
select set_config('test.dismiss_activity', (select max(id) from public.activity
  where expense_id = (select v from test.ids where k='water2'))::text, false);
select test.ok(public.unread_notification_count('00000000-0000-0000-0000-00000000000c') = 1,
  'a new expense shows as unread');
select test.as_user('00000000-0000-0000-0000-00000000000c');
insert into public.notification_dismissals (activity_id)
  values (current_setting('test.dismiss_activity')::bigint);
select test.fails($$insert into public.notification_dismissals (user_id, activity_id)
  values ('00000000-0000-0000-0000-00000000000a', current_setting('test.dismiss_activity')::bigint)$$,
  'you cannot clear someone else''s notification');
reset role;
select test.ok(public.unread_notification_count('00000000-0000-0000-0000-00000000000c') = 0,
  'a cleared notification leaves the badge');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok((select count(*) from public.notification_dismissals) = 0,
  'others cannot see what you cleared');
select public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Lemons', 'currency', 'GBP', 'amount_minor', 100,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 100)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 100))));
reset role;
select test.ok(public.unread_notification_count('00000000-0000-0000-0000-00000000000c') = 1,
  'new activity after clearing still shows');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select public.clear_notifications();
reset role;
select test.ok(public.unread_notification_count('00000000-0000-0000-0000-00000000000c') = 0
  and (select notifications_cleared_at is not null from public.profiles
       where id = '00000000-0000-0000-0000-00000000000c')
  and not exists (select 1 from public.notification_dismissals
       where user_id = '00000000-0000-0000-0000-00000000000c'),
  'Clear all hides everything so far');
select test.as_user(null);
select test.fails($$select public.clear_notifications()$$, 'signed-out callers cannot clear');
reset role;

-- A broken push setup never blocks saving.
update vault.decrypted_secrets set decrypted_secret = 'not a url' where name = 'push_function_url';
alter function net.http_post(text, jsonb, jsonb, jsonb, int) rename to http_post_off;
select test.as_user('00000000-0000-0000-0000-00000000000a');
select public.save_expense(jsonb_build_object(
  'group_id', (select v from test.ids where k='group'),
  'description', 'Ice', 'currency', 'GBP', 'amount_minor', 200,
  'payers', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'amount_minor', 200)),
  'splits', jsonb_build_array(jsonb_build_object('member_id', (select v from test.ids where k='alice_m'), 'owed_minor', 200))));
reset role;
alter function net.http_post_off(text, jsonb, jsonb, jsonb, int) rename to http_post;
select test.ok((select count(*) from public.expenses where description = 'Ice') = 1,
  'an expense still saves when the push call fails');

-- Archiving a group that is already archived (the app sends "on conflict
-- do nothing") must not fail; a plain upsert would need an update policy.
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.group_archives (user_id, group_id)
  values ('00000000-0000-0000-0000-00000000000a', (select v from test.ids where k='group'))
  on conflict do nothing;
insert into public.group_archives (user_id, group_id)
  values ('00000000-0000-0000-0000-00000000000a', (select v from test.ids where k='group'))
  on conflict do nothing;
select test.ok((select count(*) from public.group_archives
                where group_id = (select v from test.ids where k='group')) = 1,
  'archiving twice keeps one archive row');
delete from public.group_archives where group_id = (select v from test.ids where k='group');
reset role;

-- Profile → Settled groups → Delete permanently: only the owner can delete a
-- group, and its expenses and payments go with it.
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.fails($$select public.delete_group((select v from test.ids where k='group'))$$,
  'a member who is not the owner cannot delete the group');
reset role;
select test.ok(exists (select 1 from public.groups where id = (select v from test.ids where k='group')),
  'so the group is still there');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select public.delete_group((select v from test.ids where k='group'));
reset role;
select test.ok(not exists (select 1 from public.groups where id = (select v from test.ids where k='group')),
  'the owner can delete the whole group');
select test.ok(not exists (select 1 from public.expenses where group_id = (select v from test.ids where k='group'))
  and not exists (select 1 from public.payments where group_id = (select v from test.ids where k='group'))
  and not exists (select 1 from public.group_members where group_id = (select v from test.ids where k='group')),
  'its expenses, payments and members go with it');

-- ---------------------------------------------------------------- Get paid privacy
-- Alice owes Bob £5 in "Pay test"; Carol is in the group but owes nobody;
-- Dan is not in it.
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
with g as (insert into public.groups (name) values ('Pay test') returning id)
insert into test.ids select 'pay_group', id from g;
insert into public.group_members (group_id, user_id, display_name) values
  ((select v from test.ids where k='pay_group'), '00000000-0000-0000-0000-00000000000b', 'Bob'),
  ((select v from test.ids where k='pay_group'), '00000000-0000-0000-0000-00000000000c', 'Carol');
insert into test.ids
select 'pay_' || case user_id
    when '00000000-0000-0000-0000-00000000000a' then 'alice'
    when '00000000-0000-0000-0000-00000000000b' then 'bob'
    else 'carol' end, id
  from public.group_members where group_id = (select v from test.ids where k='pay_group');
insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor)
values ((select v from test.ids where k='pay_group'),
        (select v from test.ids where k='pay_bob'), (select v from test.ids where k='pay_alice'),
        'GBP', 500);

select test.as_user('00000000-0000-0000-0000-00000000000b');
select public.set_my_bank_details('Bob Brown', '12-34-56', '12345678');
insert into public.payout_methods (kind, handle) values ('monzo', 'bobbrown');
select test.ok((select sort_code from public.bank_details_for(auth.uid())) = '123456',
  'you can read your own bank details');
select test.fails($$select * from public.payout_bank$$, 'nobody reads the bank table directly');
select test.fails($$insert into public.payout_methods (kind, account_name, sort_code, account_number)
  values ('bank', 'Bob', '123456', '12345678')$$, 'bank details can no longer be stored in plain text');
select test.fails($$select public.set_my_bank_details('Bob', '1234', '12345678')$$,
  'a bad sort code is refused');

reset role;
select test.ok((select details_enc::text from public.payout_bank
  where user_id = '00000000-0000-0000-0000-00000000000b') not like '%12345678%',
  'bank details are stored encrypted');

select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok((select account_number from public.bank_details_for('00000000-0000-0000-0000-00000000000b')) = '12345678',
  'someone who owes you can see your bank details');
select test.ok((select count(*) from public.payout_methods
  where user_id = '00000000-0000-0000-0000-00000000000b') = 1, 'group mates see your Monzo username');

select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.bank_details_for('00000000-0000-0000-0000-00000000000b')) = 0,
  'a group mate who owes you nothing cannot see your bank details');
select test.ok((select count(*) from public.payout_methods
  where user_id = '00000000-0000-0000-0000-00000000000b') = 1, 'but can see your Monzo username');

select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.ok((select count(*) from public.bank_details_for('00000000-0000-0000-0000-00000000000b')) = 0
  and (select count(*) from public.payout_methods where user_id = '00000000-0000-0000-0000-00000000000b') = 0,
  'outsiders see nothing');

select test.as_user(null);
select test.fails($$select * from public.bank_details_for('00000000-0000-0000-0000-00000000000b')$$,
  'signed-out callers cannot ask for bank details');

-- Once Bob leaves, nobody in the group sees his details any more.
reset role;
update public.group_members set left_at = now() where id = (select v from test.ids where k='pay_bob');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok((select count(*) from public.bank_details_for('00000000-0000-0000-0000-00000000000b')) = 0,
  'after someone leaves, their bank details are hidden');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.payout_methods
  where user_id = '00000000-0000-0000-0000-00000000000b') = 0,
  'and so is their Monzo username');

select test.as_user('00000000-0000-0000-0000-00000000000b');
select public.clear_my_bank_details();
select test.ok((select count(*) from public.bank_details_for(auth.uid())) = 0, 'you can remove your bank details');
reset role;

-- ------------------------------------------------- Booking emails
insert into vault.decrypted_secrets (name, decrypted_secret)
values ('inbound_email_address', 'abc123@inbound.example.com')
on conflict (name) do update set decrypted_secret = excluded.decrypted_secret;

select test.as_user('00000000-0000-0000-0000-00000000000a');
create temp table inbox_a as
  select * from public.my_booking_inbox((select v from test.ids where k='pay_group'));
select test.ok((select address from inbox_a) ~ '^abc123\+[a-z0-9]{10}@inbound\.example\.com$',
  'you get a private forwarding address for the group');
select test.ok((select address from public.my_booking_inbox((select v from test.ids where k='pay_group')))
  = (select address from inbox_a), 'asking again gives the same address');
select test.fails($$insert into public.email_inboxes (group_id, member_id, user_id, token)
  values ((select v from test.ids where k='pay_group'), (select v from test.ids where k='pay_alice'),
  auth.uid(), 'aaaaaaaaaa')$$, 'addresses cannot be made directly');
select test.fails($$select public.import_booking_email('x', '{}')$$,
  'app users cannot import emails themselves');

select test.as_user('00000000-0000-0000-0000-00000000000b');
select test.fails($$select * from public.my_booking_inbox((select v from test.ids where k='pay_group'))$$,
  'someone who left cannot get an address');

select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.email_inboxes) = 0, 'you cannot see other people''s addresses');

reset role;
create temp table imp1 as select public.import_booking_email(
  (select split_part(split_part(address, '+', 2), '@', 1) from inbox_a),
  '{"kind":"booking","from_name":"Chigwell Padelstars","subject":"Court booking confirmed",
    "description":"Padel booking – Court 2","category_id":"sport","currency":"GBP",
    "amount_minor":9121,"expense_date":"2026-12-27","venue_name":"Padelstars, Chigwell",
    "booking_date":"2026-12-27","booking_start":"17:00","booking_end":"19:00",
    "external_ref":"RZoC2K1UXkfmNXHu81L1"}') r;
select test.ok((select r ->> 'status' from imp1) = 'added', 'a booking email becomes an expense');
select test.ok((select created_by = '00000000-0000-0000-0000-00000000000a' and external_ref = 'RZoC2K1UXkfmNXHu81L1'
  and booking_start = '17:00' from public.expenses where id = (select (r ->> 'expense_id')::uuid from imp1)),
  'added as the address owner, with the booking reference and time');
select test.ok((select member_id = (select v from test.ids where k='pay_alice') and amount_minor = 9121
  from public.expense_payers where expense_id = (select (r ->> 'expense_id')::uuid from imp1)),
  'paid by the address owner');
select test.ok((select array_agg(owed_minor order by owed_minor desc) = '{4561,4560}'
  from public.expense_splits where expense_id = (select (r ->> 'expense_id')::uuid from imp1)),
  'split equally between current members, odd penny to the first');
select test.ok((select count(*) from public.activity
  where expense_id = (select (r ->> 'expense_id')::uuid from imp1)) = 1
  and (select actor_id from public.activity
  where expense_id = (select (r ->> 'expense_id')::uuid from imp1)) = '00000000-0000-0000-0000-00000000000a',
  'one activity entry, by the address owner');

select test.ok((public.import_booking_email(
  (select split_part(split_part(address, '+', 2), '@', 1) from inbox_a),
  '{"kind":"booking","amount_minor":9121,"currency":"GBP","external_ref":"RZoC2K1UXkfmNXHu81L1"}') ->> 'status')
  = 'duplicate', 'the same booking forwarded twice is only added once');
select test.ok((public.import_booking_email(
  (select split_part(split_part(address, '+', 2), '@', 1) from inbox_a),
  '{"kind":"unreadable","subject":"Hello"}') ->> 'status') = 'unreadable',
  'an email without a price is logged, not added');
select test.ok((public.import_booking_email(
  (select split_part(split_part(address, '+', 2), '@', 1) from inbox_a),
  '{"kind":"gmail_code","gmail_code":"123456789","gmail_link":"https://mail.google.com/mail/vf-x"}') ->> 'status')
  = 'gmail_code', 'Gmail''s confirmation email is recognised');
select test.ok((public.import_booking_email('zzzzzzzzzz', '{"kind":"booking","amount_minor":100}') ->> 'status')
  = 'unknown_address', 'unknown addresses are ignored');

select test.as_user('00000000-0000-0000-0000-00000000000a');
select test.ok((select gmail_code from public.my_booking_inbox((select v from test.ids where k='pay_group')))
  = '123456789', 'the app can show Gmail''s confirmation code');
select test.ok((select count(*) from public.email_imports) = 4, 'you can see what arrived at your address');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.email_imports) = 0, 'other people cannot');
reset role;

-- Cancellation emails cross out the booking they cancel.
create temp table tok as
  select split_part(split_part(address, '+', 2), '@', 1) t from inbox_a;
create temp table imp2 as select public.import_booking_email((select t from tok),
  '{"kind":"booking","description":"Padel booking – Court 1","currency":"GBP","amount_minor":6840,
    "booking_date":"2027-01-02","booking_start":"10:30","booking_end":"12:30",
    "external_ref":"5gtxbKDFYHKlzHplNTpR","booking_ref":"S51QveS8KCYBrzkYhDic"}') r;
select test.ok((select booking_ref = 'S51QveS8KCYBrzkYhDic' from public.expenses
  where id = (select (r ->> 'expense_id')::uuid from imp2)), 'a confirmation keeps the booking system''s id');
create temp table imp3 as select public.import_booking_email((select t from tok),
  '{"kind":"booking","description":"Padel booking – Court 2","currency":"GBP","amount_minor":9120,
    "booking_date":"2027-01-03","booking_start":"11:30","booking_end":"13:30",
    "external_ref":"OtherRef123"}') r;
select test.ok((public.import_booking_email((select t from tok),
  '{"kind":"cancellation","external_ref":"S51QveS8KCYBrzkYhDic","booking_date":"2027-01-02","booking_start":"10:30"}')
  ->> 'status') = 'cancelled', 'a cancellation email is recognised');
select test.ok((select deleted_at is not null and deleted_note = 'Booking cancelled'
  and deleted_by = '00000000-0000-0000-0000-00000000000a'
  from public.expenses where id = (select (r ->> 'expense_id')::uuid from imp2)),
  'its booking is crossed out as cancelled, by the address owner');
select test.ok((public.import_booking_email((select t from tok),
  '{"kind":"cancellation","external_ref":"NotKnown999","booking_date":"2027-01-03","booking_start":"11:30"}')
  ->> 'status') = 'cancelled', 'a cancellation without a known reference');
select test.ok((select deleted_at is not null from public.expenses
  where id = (select (r ->> 'expense_id')::uuid from imp3)),
  'without a matching reference, the same court time is cancelled');
select test.ok((public.import_booking_email((select t from tok),
  '{"kind":"cancellation","external_ref":"S51QveS8KCYBrzkYhDic","booking_date":"2027-01-02","booking_start":"10:30"}')
  ->> 'status') = 'no_match', 'cancelling twice finds nothing the second time');

-- ---------------------------------------------------------------- Settle-up notices
-- In "Pay test": Alice settles with Carol. Carol is told, with the
-- breakdown; Dan (not in it) and Bob (left) are dropped.
reset role;
update vault.decrypted_secrets set decrypted_secret = 'https://example.supabase.co/functions/v1/send-push'
  where name = 'push_function_url';
delete from net.sent;
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into test.ids select 'settlement', public.record_settlement(
  jsonb_build_array(jsonb_build_object(
    'group_id', (select v from test.ids where k='pay_group'),
    'from_member_id', (select v from test.ids where k='pay_alice'),
    'to_member_id', (select v from test.ids where k='pay_carol'),
    'currency', 'GBP', 'amount_minor', 1234)),
  '{"version":1,"amount":{"minor":1234,"currency":"GBP","text":"£12.34"}}',
  array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000c',
        '00000000-0000-0000-0000-00000000000d', '00000000-0000-0000-0000-00000000000b']::uuid[],
  'cash');
select test.ok((select count(*) from public.payments
  where settlement_id = (select v from test.ids where k='settlement')
    and amount_minor = 1234 and method = 'cash' and created_by = auth.uid()) = 1,
  'a settle-up saves its payments, linked to it');
select test.ok((select notify from public.settlements where id = (select v from test.ids where k='settlement'))
  = array['00000000-0000-0000-0000-00000000000c']::uuid[],
  'only people still in the group are told, never the person who recorded it');
select test.fails($$select public.record_settlement(
  jsonb_build_array(jsonb_build_object(
    'group_id', (select v from test.ids where k='lonely_group'),
    'from_member_id', (select v from test.ids where k='alice_m'),
    'to_member_id', (select v from test.ids where k='alice_m'),
    'currency', 'GBP', 'amount_minor', 100)), '{}', '{}')$$,
  'you cannot record a settle-up in someone else''s group');
select test.fails($$insert into public.settlements (details) values ('{}')$$,
  'settle-ups are only made through record_settlement');
reset role;
select test.ok((select count(*) from net.sent where body ? 'settlement_id') = 1
  and (select body ->> 'settlement_id' from net.sent where body ? 'settlement_id')
      = (select v::text from test.ids where k='settlement'),
  'saving a settle-up asks send-push to send the breakdown');
select test.ok((select count(*) from public.settlement_targets((select v from test.ids where k='settlement'))) = 1
  and (select email from public.settlement_targets((select v from test.ids where k='settlement'))
       where user_id = '00000000-0000-0000-0000-00000000000c') = 'carol@example.com'
  and (select ios_tokens from public.settlement_targets((select v from test.ids where k='settlement'))
       where user_id = '00000000-0000-0000-0000-00000000000c') = array['token-carol-1234567890'],
  'settlement targets carry each person''s email and phones');
update public.profiles set notify_email = false where id = '00000000-0000-0000-0000-00000000000c';
select test.ok(not (select wants_email from public.settlement_targets((select v from test.ids where k='settlement'))
  where user_id = '00000000-0000-0000-0000-00000000000c'), 'the email switch stops emails');
update public.profiles set notify_email = true where id = '00000000-0000-0000-0000-00000000000c';

-- Carol gets the full breakdown, so not the plain "Bob recorded a payment".
select set_config('test.pay_activity', (select a.id::text from public.activity a
  join public.payments p on p.id = a.payment_id
  where p.settlement_id = (select v from test.ids where k='settlement')), false);
select test.ok((select count(*) from public.push_targets(current_setting('test.pay_activity')::bigint)) = 0,
  'people told about a settle-up don''t also get the plain payment push');

select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.settlements) = 1, 'the person told can read the breakdown');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.ok((select count(*) from public.settlements) = 0, 'nobody else can');
select test.fails($$select * from public.settlement_targets(gen_random_uuid())$$,
  'app users cannot read settle-up targets');
select test.fails($$select * from public.due_settle_reminders()$$, 'or reminder lists');
reset role;

-- ---------------------------------------------------------------- End-of-trip reminders
-- "Pay test" ended yesterday where everyone lives: Alice and Carol still
-- have balances there; Bob has left; Dan isn't in it.
update public.groups set start_date = current_date - 5, end_date = current_date - 1
  where id = (select v from test.ids where k='pay_group');
update public.profiles set time_zone = 'UTC'
  where id in ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b',
               '00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.due_settle_reminders()
  where group_id = (select v from test.ids where k='pay_group')) = case when extract(hour from now() at time zone 'UTC') >= 9 then 2 else 0 end,
  'the day after a trip ends (from 9am), people with balances are due a reminder');
select test.ok(not exists (select 1 from public.due_settle_reminders()
  where user_id in ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000d')),
  'people who left or were never in it are not reminded');
select test.ok((select sum(balance_minor) from public.settle_reminder_group((select v from test.ids where k='pay_group'))) = 0
  and (select balance_minor from public.settle_reminder_group((select v from test.ids where k='pay_group'))
       where user_id = '00000000-0000-0000-0000-00000000000c') < 0
  and (select email from public.settle_reminder_group((select v from test.ids where k='pay_group'))
       where user_id = '00000000-0000-0000-0000-00000000000c') = 'carol@example.com',
  'the reminder knows each balance, name and email');
insert into public.settle_reminders (group_id, user_id)
select group_id, user_id from public.due_settle_reminders();
select test.ok(not exists (select 1 from public.due_settle_reminders()
  where group_id = (select v from test.ids where k='pay_group')), 'each person is reminded once');
update public.groups set end_date = current_date
  where id = (select v from test.ids where k='pay_group');
delete from public.settle_reminders;
select test.ok(not exists (select 1 from public.due_settle_reminders()
  where group_id = (select v from test.ids where k='pay_group')), 'not before the trip has ended');
update public.groups set start_date = null, end_date = null
  where id = (select v from test.ids where k='pay_group');
select test.ok(not exists (select 1 from public.due_settle_reminders()
  where group_id = (select v from test.ids where k='pay_group')), 'groups without dates are never reminded');

-- ---------------------------------------------------------------- Reports
select set_config('test.rep_group', (select v::text from test.ids where k='pay_group'), false);
select set_config('test.rep_alice', (select id::text from public.group_members
  where group_id = current_setting('test.rep_group')::uuid
    and user_id = '00000000-0000-0000-0000-00000000000a'), false);
select set_config('test.rep_carol', (select id::text from public.group_members
  where group_id = current_setting('test.rep_group')::uuid
    and user_id = '00000000-0000-0000-0000-00000000000c'), false);

select test.as_user('00000000-0000-0000-0000-00000000000c');
select public.report_content('person', current_setting('test.rep_group')::uuid,
  current_setting('test.rep_alice')::uuid, 'harassment', '  Rude notes  ');
select public.report_content('group', current_setting('test.rep_group')::uuid,
  current_setting('test.rep_group')::uuid, 'spam', '  ');
select test.fails($$select * from public.content_reports$$, 'nobody can read reports in the app');
select test.fails($$insert into public.content_reports (kind, reason, target_id)
  values ('group', 'spam', gen_random_uuid())$$, 'or write them directly');
select test.fails($$select public.report_content('person', current_setting('test.rep_group')::uuid,
  current_setting('test.rep_carol')::uuid, 'spam')$$, 'cannot report yourself');
select test.fails($$select public.report_content('expense', current_setting('test.rep_group')::uuid,
  gen_random_uuid(), 'spam')$$, 'cannot report an expense that is not in the group');
select test.fails($$select public.report_content('group', current_setting('test.rep_group')::uuid,
  current_setting('test.rep_group')::uuid, 'nonsense')$$, 'the reason must be one we offer');
select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.fails($$select public.report_content('group', current_setting('test.rep_group')::uuid,
  current_setting('test.rep_group')::uuid, 'spam')$$, 'outsiders cannot report a group');
select test.as_user(null);
select test.fails($$select public.report_content('group', current_setting('test.rep_group')::uuid,
  current_setting('test.rep_group')::uuid, 'spam')$$, 'signed-out people cannot report');
reset role;

select test.ok((select count(*) from public.content_reports) = 2, 'both reports are kept');
select test.ok((select details = 'Rude notes' and snapshot ->> 'name' is not null
    and snapshot ->> 'group_name' is not null
    and reporter_id = '00000000-0000-0000-0000-00000000000c'
    and reported_user_id = '00000000-0000-0000-0000-00000000000a'
  from public.content_reports where kind = 'person'),
  'a report keeps who, about whom and a copy of what was reported');
select test.ok((select details is null from public.content_reports where kind = 'group'),
  'blank details are left empty');
select test.ok((select count(*) from net.sent s join public.content_reports r
  on s.body ->> 'report_id' = r.id::text) = 2, 'each report is sent on to support');

-- An expense someone else added, copied as it was when reported.
do $$
declare
  e public.expenses;
begin
  select x.* into e from public.expenses x
    join public.group_members m on m.group_id = x.group_id
      and m.user_id is not null and m.left_at is null
      and m.user_id is distinct from x.created_by
    limit 1;
  perform set_config('test.rep_expense', e.id::text, false);
  perform set_config('test.rep_expense_group', e.group_id::text, false);
  perform set_config('test.rep_expense_user', (select m.user_id::text
    from public.group_members m where m.group_id = e.group_id
      and m.user_id is not null and m.left_at is null
      and m.user_id is distinct from e.created_by limit 1), false);
end $$;
select test.as_user(current_setting('test.rep_expense_user')::uuid);
select public.report_content('expense', current_setting('test.rep_expense_group')::uuid,
  current_setting('test.rep_expense')::uuid, 'scam');
reset role;
select test.ok((select r.snapshot ->> 'description' = e.description
    and (r.snapshot ->> 'amount_minor')::bigint = e.amount_minor
    and r.reported_user_id is not distinct from e.created_by
  from public.content_reports r join public.expenses e on e.id = r.target_id
  where r.kind = 'expense'), 'an expense report copies the expense');

insert into public.content_reports (kind, reason, target_id, reporter_id)
select 'group', 'spam', gen_random_uuid(), '00000000-0000-0000-0000-00000000000c'
from generate_series(1, 20);
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.fails($$select public.report_content('group', current_setting('test.rep_group')::uuid,
  current_setting('test.rep_group')::uuid, 'spam')$$, 'at most 20 reports a day');
reset role;

-- ---------------------------------------------------------------- Pinned groups
select test.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.pinned_groups (user_id, group_ids)
  values (auth.uid(), array['10000000-0000-0000-0000-000000000001']::uuid[])
  on conflict (user_id) do update set group_ids = excluded.group_ids;
insert into public.pinned_groups (user_id, group_ids)
  values (auth.uid(), array['10000000-0000-0000-0000-000000000002',
                            '10000000-0000-0000-0000-000000000001']::uuid[])
  on conflict (user_id) do update set group_ids = excluded.group_ids;
select test.ok((select group_ids[1] from public.pinned_groups)
  = '10000000-0000-0000-0000-000000000002', 'saving pins again replaces the order');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.pinned_groups) = 0, 'pins are private');
select test.fails($$insert into public.pinned_groups (user_id, group_ids)
  values ('00000000-0000-0000-0000-00000000000d', '{}')$$, 'cannot pin for someone else');
update public.pinned_groups set group_ids = '{}';
reset role;
select test.ok((select cardinality(group_ids) from public.pinned_groups
  where user_id = '00000000-0000-0000-0000-00000000000a') = 2,
  'nor change someone else''s pins');

-- ---------------------------------------------------------------- Settle together
-- Alice, Bob and Carol. Bob is owed 30, Alice owes 40, Carol is owed 10.
-- Alice and Carol are the couple: together they owe Bob 30.
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
with g as (insert into public.groups (name) values ('Couple test') returning id)
insert into test.ids select 'c_group', id from g;
insert into public.group_members (group_id, user_id, display_name) values
  ((select v from test.ids where k='c_group'), '00000000-0000-0000-0000-00000000000b', 'Bob'),
  ((select v from test.ids where k='c_group'), '00000000-0000-0000-0000-00000000000c', 'Carol');
insert into test.ids
select 'c_' || case user_id
    when '00000000-0000-0000-0000-00000000000a' then 'alice'
    when '00000000-0000-0000-0000-00000000000b' then 'bob'
    else 'carol' end, id
  from public.group_members where group_id = (select v from test.ids where k='c_group');
insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor) values
  ((select v from test.ids where k='c_group'), (select v from test.ids where k='c_bob'),
   (select v from test.ids where k='c_alice'), 'GBP', 3000),
  ((select v from test.ids where k='c_group'), (select v from test.ids where k='c_carol'),
   (select v from test.ids where k='c_alice'), 'GBP', 1000);

select test.as_user('00000000-0000-0000-0000-00000000000b');
select public.set_my_bank_details('Bob Brown', '12-34-56', '12345678');
select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select count(*) from public.bank_details_for('00000000-0000-0000-0000-00000000000b')) = 0,
  'on her own, Carol owes Bob nothing and cannot see his bank details');

select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.fails($$select public.link_couple((select v from test.ids where k='c_group'),
  (select v from test.ids where k='c_alice'), (select v from test.ids where k='c_carol'))$$,
  'an outsider cannot link two people');
select test.as_user(null);
select test.fails($$select public.link_couple(gen_random_uuid(), gen_random_uuid(), gen_random_uuid())$$,
  'nor can someone signed out');

select test.as_user('00000000-0000-0000-0000-00000000000b');
select test.fails($$insert into public.settle_couples (group_id, member_a, member_b)
  values ((select v from test.ids where k='c_group'), (select v from test.ids where k='c_alice'),
          (select v from test.ids where k='c_carol'))$$, 'couples are only made through link_couple');
select test.fails($$select public.link_couple((select v from test.ids where k='c_group'),
  (select v from test.ids where k='c_alice'), (select v from test.ids where k='c_alice'))$$,
  'nobody is a couple on their own');
select test.fails($$select public.link_couple((select v from test.ids where k='c_group'),
  (select v from test.ids where k='c_alice'), (select v from test.ids where k='pay_carol'))$$,
  'both must be in the group');
select public.link_couple((select v from test.ids where k='c_group'),
  (select v from test.ids where k='c_alice'), (select v from test.ids where k='c_carol'));
select test.ok((select count(*) from public.settle_couples) = 1, 'the group sees the couple');
select test.fails($$select public.link_couple((select v from test.ids where k='c_group'),
  (select v from test.ids where k='c_carol'), (select v from test.ids where k='c_bob'))$$,
  'nobody can be in two couples');
select test.fails($$select * from public.settle_balances((select v from test.ids where k='c_group'))$$,
  'the joint balances are internal');

select test.as_user('00000000-0000-0000-0000-00000000000d');
select test.ok((select count(*) from public.settle_couples) = 0, 'outsiders see no couples');
select test.fails($$select public.unlink_couple((select v from test.ids where k='c_group'),
  (select v from test.ids where k='c_alice'))$$, 'and cannot unlink one');

select test.as_user('00000000-0000-0000-0000-00000000000c');
select test.ok((select sort_code from public.bank_details_for('00000000-0000-0000-0000-00000000000b')) = '123456',
  'linked, either of them can pay Bob, so Carol sees his bank details');
reset role;
select test.ok((select count(*) from public.settle_balances((select v from test.ids where k='c_group'))
    where balance_minor = -3000) = 2
  and (select balance_minor from public.settle_balances((select v from test.ids where k='c_group'))
    where member_id = (select v from test.ids where k='c_bob')) = 3000,
  'both halves of the couple owe the joint amount');

-- Carol pays Bob for both. Alice is left at -40 and Carol at +40, which is
-- between the two of them.
update public.groups set start_date = current_date - 5, end_date = current_date - 2
  where id = (select v from test.ids where k='c_group');
delete from public.settle_reminders;
select test.ok((select count(*) from public.due_settle_reminders()
    where group_id = (select v from test.ids where k='c_group'))
  = (select count(*) from public.profiles p where p.id in ('00000000-0000-0000-0000-00000000000a',
      '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000c')
     and p.notify_payments
     and extract(hour from now() at time zone coalesce(nullif(p.time_zone, ''), 'Europe/London')) >= 9),
  'while they owe, both of the couple are due a reminder');
select test.ok((select count(distinct couple_id) from public.settle_reminder_group((select v from test.ids where k='c_group'))) = 1
  and (select count(*) from public.settle_reminder_group((select v from test.ids where k='c_group'))
       where couple_id is not null) = 2, 'the reminder says who is a couple');
insert into public.payments (group_id, from_member_id, to_member_id, currency, amount_minor) values
  ((select v from test.ids where k='c_group'), (select v from test.ids where k='c_carol'),
   (select v from test.ids where k='c_bob'), 'GBP', 3000);
select test.ok(not exists (select 1 from public.settle_balances((select v from test.ids where k='c_group'))
  where balance_minor <> 0), 'one payment from either of them squares the couple');
select test.ok(not exists (select 1 from public.due_settle_reminders()
  where group_id = (select v from test.ids where k='c_group')), 'and nobody is reminded');

select test.as_user('00000000-0000-0000-0000-00000000000a');
select public.unlink_couple((select v from test.ids where k='c_group'), (select v from test.ids where k='c_alice'));
reset role;
select test.ok((select count(*) from public.settle_balances((select v from test.ids where k='c_group'))
  where balance_minor in (-4000, 4000)) = 2, 'unlinked, what is left between them shows again');
select test.as_user('00000000-0000-0000-0000-00000000000a');
select public.link_couple((select v from test.ids where k='c_group'),
  (select v from test.ids where k='c_alice'), (select v from test.ids where k='c_carol'));
select public.delete_group((select v from test.ids where k='c_group'));
reset role;
select test.ok((select count(*) from public.settle_couples) = 0, 'deleting the group removes the couple');
