-- Padel joins the group types (own cover photo and icon in the app).
alter table public.groups drop constraint if exists groups_kind_check;
alter table public.groups
  add constraint groups_kind_check
  check (kind in ('trip', 'home', 'couple', 'friends', 'sport', 'padel', 'other'));
