-- Private storage buckets. Paths start with the group id so access can follow
-- group membership:  receipts/<group_id>/<expense_id>/<file>
--                    group-images/<group_id>/<file>
--                    avatars/<user_id>/<file>

insert into storage.buckets (id, name, public)
values
  ('receipts', 'receipts', false),
  ('group-images', 'group-images', false),
  ('avatars', 'avatars', false)
on conflict (id) do nothing;

create policy "group members read group files"
  on storage.objects for select to authenticated
  using (
    bucket_id in ('receipts', 'group-images')
    and public.is_group_member(((storage.foldername(name))[1])::uuid)
  );

create policy "group members upload group files"
  on storage.objects for insert to authenticated
  with check (
    bucket_id in ('receipts', 'group-images')
    and public.is_group_member(((storage.foldername(name))[1])::uuid)
  );

create policy "group members delete group files"
  on storage.objects for delete to authenticated
  using (
    bucket_id in ('receipts', 'group-images')
    and public.is_group_member(((storage.foldername(name))[1])::uuid)
  );

create policy "avatars readable by signed-in users"
  on storage.objects for select to authenticated
  using (bucket_id = 'avatars');

create policy "users manage their own avatar"
  on storage.objects for all to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
