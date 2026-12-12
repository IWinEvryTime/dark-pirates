-- =====================================================================
--  Dark Pirates App: Dressur-Figuren
--  Ansehen: alle angemeldeten Mitglieder.
--  Bearbeiten, Videos hochladen, neue Figuren: nur Leitung und darüber.
--  Videos liegen im Speicher-Bucket "dressur" (höchstens 50 MB pro Video).
-- =====================================================================

create table if not exists public.dressur_figures (
  id bigint generated always as identity primary key,
  pos int not null default 0,
  section text not null default 'Beginner' check (char_length(section) between 1 and 40),
  name text not null default '' check (char_length(name) <= 60),
  body text not null default '' check (char_length(body) <= 2000),
  video_path text,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid()
);
alter table public.dressur_figures enable row level security;

drop policy if exists "Crew sieht Dressur" on public.dressur_figures;
create policy "Crew sieht Dressur" on public.dressur_figures
  for select to authenticated using (public.my_role() <> '');
drop policy if exists "Leitung legt Figuren an" on public.dressur_figures;
create policy "Leitung legt Figuren an" on public.dressur_figures
  for insert to authenticated with check (public.my_role() in ('dev', 'kapitaen', 'offizier'));
drop policy if exists "Leitung ändert Figuren" on public.dressur_figures;
create policy "Leitung ändert Figuren" on public.dressur_figures
  for update to authenticated
  using (public.my_role() in ('dev', 'kapitaen', 'offizier'))
  with check (public.my_role() in ('dev', 'kapitaen', 'offizier'));
drop policy if exists "Leitung löscht Figuren" on public.dressur_figures;
create policy "Leitung löscht Figuren" on public.dressur_figures
  for delete to authenticated using (public.my_role() in ('dev', 'kapitaen', 'offizier'));

revoke all on public.dressur_figures from anon, authenticated;
grant select, insert, update, delete on public.dressur_figures to authenticated;

create or replace function public.dressur_touch()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  new.updated_by := auth.uid();
  if tg_op = 'INSERT' and new.pos = 0 then
    new.pos := coalesce((select max(pos) from public.dressur_figures), 0) + 1;
  end if;
  return new;
end $$;
drop trigger if exists dressur_touch on public.dressur_figures;
create trigger dressur_touch before insert or update on public.dressur_figures
  for each row execute function public.dressur_touch();

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'dressur_figures') then
    alter publication supabase_realtime add table public.dressur_figures;
  end if;
end $$;

-- Speicher für die Videos
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('dressur', 'dressur', true, 52428800, array['video/mp4', 'video/webm', 'video/quicktime', 'video/x-matroska', 'video/ogg'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Dressur Videos lesen" on storage.objects;
create policy "Dressur Videos lesen" on storage.objects
  for select to authenticated using (bucket_id = 'dressur');
drop policy if exists "Dressur Videos hochladen" on storage.objects;
create policy "Dressur Videos hochladen" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'dressur' and public.my_role() in ('dev', 'kapitaen', 'offizier'));
drop policy if exists "Dressur Videos ändern" on storage.objects;
create policy "Dressur Videos ändern" on storage.objects
  for update to authenticated
  using (bucket_id = 'dressur' and public.my_role() in ('dev', 'kapitaen', 'offizier'));
drop policy if exists "Dressur Videos löschen" on storage.objects;
create policy "Dressur Videos löschen" on storage.objects
  for delete to authenticated
  using (bucket_id = 'dressur' and public.my_role() in ('dev', 'kapitaen', 'offizier'));

-- Die Figuren aus dem Video (nur beim ersten Mal)
insert into public.dressur_figures (pos, name, body)
select v.pos, v.name, v.body
from (values
  (1, 'Curl', $t$→ Beim 1ten „ Marsch“ eine Pfeiltaste (A oder D Taste) gedrückt halten und einen ganzen Kreis reiten.$t$),
  (2, 'Fate', $t$→ Erst eine Curl in die angesagte Richtung reiten - danach eine Curl in die entgegengesetzte Richtung reiten.
(Beachten: in der Mitte werden 2 Schritte gemacht)$t$),
  (3, 'Destiny', $t$→ Zwei Curl's in die angesagte Richtung - danach eine Curl in die entgegengesetzte Richtung reiten.$t$),
  (4, 'Back Curl', $t$→ Aus dem Stand rückwärts eine Curl reiten - danach wieder anhalten$t$),
  (5, 'Strike', $t$→ im Kanter eine Curl in die angesagte Richtung reiten - wenn die Vorderhufen wieder auf der ursprünglichen Linie sind, Steigen (Wichtig ist das man im Slant ist dann weiterreitet, nach dem Steigen)$t$),
  (6, 'Keyhole', $t$→ Ein 3/4 Curl reiten und danach gerade weiterlaufen$t$),
  (7, 'Coil', $t$→ Erst eine Keyhole reiten - danach anhalten, sobald man gerade ist$t$),
  (8, 'I-Curl', $t$→ Erst eine Schritt Curl dann eine Trab Curl
(Beide Curls werden in die selbe Richtung geritten)$t$),
  (9, 'Bee-Curl', $t$→ Zuerst eine Trab Curl dann eine Kanter Curl
(Beide Curls werden in die selbe Richtung geritten)$t$),
  (10, 'Delayed', $t$→ Beim 1 „ Marsch“ eine Trab Curl reiten - beim 2 „ Marsch“ eine Kanter Curl reiten.
(Beide Curls werden in die selbe Richtung geritten)$t$),
  (11, 'Comb', $t$→ Beim „ Marsch“ machen alle gleichzeitig eine 90°- Wendung, sodass eine Kamm Aufstellung entsteht, Danach reiten alle gemeinsam durch die Bahn.$t$),
  (12, 'Curl Comb', $t$→ Beim „Marsch“ eine Curl reiten - danach direkt in denn Kamm Aufstellung reiten.$t$),
  (13, 'Couple', $t$→ Die Reiter werden in Gruppen aufgeteilt Gruppe 1 und Gruppe 2, sodass jeder einen Partner hat. Die Einser reiten einen Kamm , während die Zweier den Einser folgen$t$),
  (14, 'Ladder', $t$→ Beim 1 „ Marsch“ eine Curl Comb in die angesagte Richtung reiten - Beim 2 „ Marsch“ eine Curl Comb in die entgegengesetzte Richtung reiten anschließend wieder in einer Linie zusammen kommen.$t$),
  (15, 'Switch', $t$→ Es gibt eine Gruppe 1 und eine Gruppe 2 beide reiten auf der Langen Seiten rechts und links. Auf „Marsch“ reiten beide Gruppen einen Comb, ihr reitet aneinander vorbei und ordnen sich danach wieder rechts und links auf der langen Seite wieder ein.$t$),
  (16, 'Dodge', $t$→ Beim „Marsch“ Erst eine Curl Over nach Links mit 2 Schritten in der Mitte - danach eine Curl Over nach rechts. Dadurch entsteht die Form eines (S)
( Achtung : je nach welche Richtung angesagt wird kann es auch sein das man erst nach rechts und dann nach links reitet !)$t$),
  (17, 'Buckle', $t$→ Beim 1 „Marsch“ eine Curl Over in die angesagte Richtung reiten - beim 2 „Marsch“ noch mal eine Curl Over so das man wieder auf die Mittellinie reitet.$t$),
  (18, 'Key Curl', $t$→ Bei „Marsch“ eine Curl in die angesagte Richtung reiten - direkt danach eine Keyhole in die selbe Richtung reiten, dadurch entsteht ein kam.$t$),
  (19, 'Bristle', $t$→ Beim 1. „Marsch“ eine Comb reiten, beim 2. „Marsch“ einen Curl Over von der Linie weg reiten und sich danach an der Bande wieder in die Reihe einreihen.
(die Forms eines 0)$t$),
  (20, 'Retreat Curl', $t$→ beim „Marsch“ eine Curl reiten - danach eine Curl Over in dieselbe Richtung reiten.$t$),
  (21, 'Wave', $t$→ Beim „Marsch“ reitet Gruppe 1 in die angesagte Richtung - Gruppe 2 reitet eine Curl in die entgegengesetzte Richtung.$t$),
  (22, 'Twist', $t$→ Beim „Marsch“ reitet Gruppe 1 eine Fate in die angesagte Richtung - Gruppe 2 reitet eine Fate in die entgegengesetzte Richtung.
( Beachten: in der Mitte 2 Schritte)$t$),
  (23, 'Thread', $t$→ Beim „Marsch“ reitet Gruppe 1 eine Curl , wehrend Gruppe 2 den Einsern hinterher reiten.$t$),
  (24, 'Feather', $t$→ Bei „Marsch“ reiten Gruppe 1 einen Comb in die angesagte Richtung - Gruppe 2 reitet einen Comb in die entgegengesetzte Richtung.$t$),
  (25, 'Slant', $t$→ Bei „Marsch“ reiten alle Schräg in die angesagte Richtung, bis alle am Rand der Bande wieder eingereiht sind.$t$),
  (26, 'Back Slant', $t$→ Bei „Marsch“ reiten alle eine 135°- Wendung schräg auf die hintere Diagonale Linie.$t$),
  (27, 'Bear', $t$→ bei „Marsch“ eine Curl Over reiten - danach über die schräge Linie zurück zur ursprüngliche Linie reiten.$t$),
  (28, 'Curl Slant', $t$→ Bei „Marsch“ eine Curl reiten - direkt danach einen Slant.$t$),
  (29, 'Bear Belt', $t$→ der Vordermann reitet bei „Marsch“ einen Bear - die anderen folgen den Vordermann.$t$),
  (30, 'Wolf', $t$→ Bei „Marsch“ bleiben alle stehen, beim 2 „Marsch“ Steigen und machen eine Vierteldrehung in die angesagte Richtung.$t$)
) as v(pos, name, body)
where not exists (select 1 from public.dressur_figures);

-- Prüfung
select
  (select count(*) from public.dressur_figures) as figuren,
  (select count(*) from storage.buckets where id = 'dressur') as video_speicher,
  (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'Dressur%') as speicher_regeln,
  (select count(*) from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'dressur_figures') as live;
