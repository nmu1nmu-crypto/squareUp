-- Net balance per member per currency, for each group.
--
-- balance_minor > 0: the group owes this member.
-- balance_minor < 0: this member owes the group.
-- Each (group, currency) sums to zero.
--
-- security_invoker makes the view respect the caller's RLS, so people only
-- see balances for their own groups.

create or replace view public.member_balances
with (security_invoker = true)
as
with lines as (
  select e.group_id, e.currency, p.member_id, p.amount_minor as delta
  from public.expenses e
  join public.expense_payers p on p.expense_id = e.id
  where e.deleted_at is null
  union all
  select e.group_id, e.currency, s.member_id, -s.owed_minor
  from public.expenses e
  join public.expense_splits s on s.expense_id = e.id
  where e.deleted_at is null
  union all
  select group_id, currency, from_member_id, amount_minor
  from public.payments where deleted_at is null
  union all
  select group_id, currency, to_member_id, -amount_minor
  from public.payments where deleted_at is null
)
select group_id, member_id, currency, sum(delta)::bigint as balance_minor
from lines
group by group_id, member_id, currency;

comment on view public.member_balances is
  'Net balance (minor units) per group member and currency. Positive = is owed.';
