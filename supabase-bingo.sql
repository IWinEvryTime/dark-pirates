-- =====================================================================
--  Dark Pirates App: Foto-Bingo (Freizeit)
--  Leitung, Besitzerin und Developer laden ein Bingo-Foto hoch und legen
--  das Raster fest. Alle sehen es; jede Person kreuzt für sich selbst an
--  und sieht nur ihre eigenen Kreuze.
-- =====================================================================

create table if not exists public.bingo_cards (
  id bigint generated always as identity primary key,
  image_path text not null check (char_length(image_path) <= 300),
  rows int not null default 5 check (rows between 1 and 10),
  cols int not null default 5 check (cols between 1 and 10),
  pad_top numeric not null default 0 check (pad_top between 0 and 80),
  pad_bottom numeric not null default 0 check (pad_bottom between 0 and 80),
  pad_left numeric not null default 0 check (pad_left between 0 and 80),
  pad_right numeric not null default 0 check (pad_right between 0 and 80),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table if not exists public.bingo_marks (
  card_id bigint not null references public.bingo_cards(id) on delete cascade,
  user_id uuid not null default auth.uid(),
  cells int[] not null default '{}' check (cardinality(cells) <= 100),
  updated_at timestamptz not null default now(),
  primary key (card_id, user_id)
);

alter table public.bingo_cards enable row level security;
alter table public.bingo_marks enable row level security;

drop policy if exists "Crew sieht Bingo" on public.bingo_cards;
create policy "Crew sieht Bingo" on public.bingo_cards
  for select to authenticated using (public.my_role() <> '');
drop policy if exists "Leitung legt Bingo an" on public.bingo_cards;
create policy "Leitung legt Bingo an" on public.bingo_cards
  for insert to authenticated with check (public.my_role() in ('dev', 'kapitaen', 'offizier'));
drop policy if exists "Leitung ändert Bingo" on public.bingo_cards;
create policy "Leitung ändert Bingo" on public.bingo_cards
  for update to authenticated
  using (public.my_role() in ('dev', 'kapitaen', 'offizier'))
  with check (public.my_role() in ('dev', 'kapitaen', 'offizier'));
drop policy if exists "Leitung löscht Bingo" on public.bingo_cards;
create policy "Leitung löscht Bingo" on public.bingo_cards
  for delete to authenticated using (public.my_role() in ('dev', 'kapitaen', 'offizier'));

-- Kreuze: jede Person sieht und ändert nur ihre eigenen
drop policy if exists "Eigene Kreuze lesen" on public.bingo_marks;
create policy "Eigene Kreuze lesen" on public.bingo_marks
  for select to authenticated using (user_id = auth.uid());
drop policy if exists "Eigene Kreuze anlegen" on public.bingo_marks;
create policy "Eigene Kreuze anlegen" on public.bingo_marks
  for insert to authenticated with check (user_id = auth.uid() and public.my_role() <> '');
drop policy if exists "Eigene Kreuze ändern" on public.bingo_marks;
create policy "Eigene Kreuze ändern" on public.bingo_marks
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "Eigene Kreuze löschen" on public.bingo_marks;
create policy "Eigene Kreuze löschen" on public.bingo_marks
  for delete to authenticated using (user_id = auth.uid());

revoke all on public.bingo_cards, public.bingo_marks from anon, authenticated;
grant select, insert, update, delete on public.bingo_cards, public.bingo_marks to authenticated;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'bingo_cards') then
    alter publication supabase_realtime add table public.bingo_cards;
  end if;
end $$;

-- Speicher für die Bingo-Fotos (höchstens 10 MB)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('bingo', 'bingo', true, 10485760, array['image/webp', 'image/jpeg', 'image/png'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Bingo Fotos lesen" on storage.objects;
create policy "Bingo Fotos lesen" on storage.objects
  for select to authenticated using (bucket_id = 'bingo');
drop policy if exists "Bingo Fotos hochladen" on storage.objects;
create policy "Bingo Fotos hochladen" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'bingo' and public.my_role() in ('dev', 'kapitaen', 'offizier'));
drop policy if exists "Bingo Fotos löschen" on storage.objects;
create policy "Bingo Fotos löschen" on storage.objects
  for delete to authenticated
  using (bucket_id = 'bingo' and public.my_role() in ('dev', 'kapitaen', 'offizier'));

-- Prüfung
select
  (select count(*) from pg_policies where tablename in ('bingo_cards', 'bingo_marks')) as tabellen_regeln,
  (select count(*) from pg_policies where schemaname = 'storage' and policyname like 'Bingo%') as speicher_regeln,
  (select count(*) from storage.buckets where id = 'bingo') as speicher;
