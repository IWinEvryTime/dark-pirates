-- =====================================================================
--  Dark Pirates App: Dressur
--  Alle sehen die Dressur; Reitlehrerin und höher (Leitung, Besitzerin,
--  Developer) dürfen Figuren und Videos anlegen, ändern und löschen.
-- =====================================================================

drop policy if exists "Crew sieht Dressur" on public.dressur_figures;
create policy "Crew sieht Dressur" on public.dressur_figures
  for select to authenticated using (public.my_role() <> '');

drop policy if exists "Leitung legt Figuren an" on public.dressur_figures;
create policy "Leitung legt Figuren an" on public.dressur_figures
  for insert to authenticated
  with check (public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'));

drop policy if exists "Leitung ändert Figuren" on public.dressur_figures;
create policy "Leitung ändert Figuren" on public.dressur_figures
  for update to authenticated
  using (public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'))
  with check (public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'));

drop policy if exists "Leitung löscht Figuren" on public.dressur_figures;
create policy "Leitung löscht Figuren" on public.dressur_figures
  for delete to authenticated
  using (public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'));

drop policy if exists "Dressur Videos hochladen" on storage.objects;
create policy "Dressur Videos hochladen" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'dressur' and public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'));

drop policy if exists "Dressur Videos ändern" on storage.objects;
create policy "Dressur Videos ändern" on storage.objects
  for update to authenticated
  using (bucket_id = 'dressur' and public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'));

drop policy if exists "Dressur Videos löschen" on storage.objects;
create policy "Dressur Videos löschen" on storage.objects
  for delete to authenticated
  using (bucket_id = 'dressur' and public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'));

-- Prüfung: Regeln, die Reitlehrerin enthalten
select count(*) as regeln_mit_reitlehrerin
from pg_policies
where (tablename = 'dressur_figures' or policyname like 'Dressur Videos%')
  and (coalesce(qual, '') || coalesce(with_check, '')) like '%reitlehrerin%';
