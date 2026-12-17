-- What a group is for (Trip, Home, ...). Drives the default cover art and the
-- "4 members · Trip" subtitle in the app.
alter table public.groups
  add column kind text not null default 'other'
  check (kind in ('trip', 'home', 'couple', 'friends', 'sport', 'other'));
