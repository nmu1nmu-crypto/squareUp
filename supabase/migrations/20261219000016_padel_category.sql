-- A Padel expense type, so padel bookings (typed or emailed) aren't just
-- "Sport". Existing padel expenses move to it.
insert into public.categories (id, name, icon, sort_order)
values ('padel', 'Padel', 'sports_tennis', 105)
on conflict (id) do nothing;

update public.expenses
set category_id = 'padel'
where category_id = 'sport'
  and description ilike '%padel%';
