-- =====================================================================
--  Dark Pirates App: Foto-Bingo, Gewinner und Neustart
--  * Wer eine volle Reihe, Spalte oder Diagonale hat, meldet "Bingo".
--    Der Server prüft das und alle sehen "Herzlichen Glückwunsch".
--  * Leitung und höher können Gewinner wieder entfernen oder das
--    ganze Bingo neu starten (alle Kreuze und Gewinner weg).
--  * Mit "Namen beim Ankreuzen" müssen alle Namen verschieden sein.
-- =====================================================================

alter table public.bingo_cards add column if not exists round int not null default 0;

create table if not exists public.bingo_wins (
  id bigint generated always as identity primary key,
  card_id bigint not null references public.bingo_cards(id) on delete cascade,
  user_id uuid not null,
  name text not null default '',
  created_at timestamptz not null default now(),
  unique (card_id, user_id)
);
alter table public.bingo_wins enable row level security;

drop policy if exists "Crew sieht Bingo-Gewinner" on public.bingo_wins;
create policy "Crew sieht Bingo-Gewinner" on public.bingo_wins
  for select to authenticated using (public.my_role() <> '');
drop policy if exists "Leitung entfernt Bingo-Gewinner" on public.bingo_wins;
create policy "Leitung entfernt Bingo-Gewinner" on public.bingo_wins
  for delete to authenticated using (public.my_role() in ('dev', 'kapitaen', 'offizier'));

revoke all on public.bingo_wins from anon, authenticated;
grant select, delete on public.bingo_wins to authenticated;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'bingo_wins') then
    alter publication supabase_realtime add table public.bingo_wins;
  end if;
end $$;

-- Namen müssen verschieden sein (Groß/klein egal)
create or replace function public.bingo_names_check()
returns trigger language plpgsql set search_path = public as $$
begin
  if (select count(*) from jsonb_each_text(new.names))
     <> (select count(distinct lower(btrim(value))) from jsonb_each_text(new.names)) then
    raise exception 'Jeder Name darf nur einmal vorkommen.';
  end if;
  return new;
end $$;
drop trigger if exists bingo_names_check on public.bingo_marks;
create trigger bingo_names_check before insert or update on public.bingo_marks
  for each row execute function public.bingo_names_check();

-- Bingo melden: der Server prüft, ob wirklich eine Reihe voll ist
create or replace function public.bingo_claim(c bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  card public.bingo_cards;
  cells int[];
  r int; s int; ok boolean; found_line boolean := false;
  who text; new_id bigint;
begin
  if public.my_role() = '' then raise exception 'Nur für Crew-Mitglieder.'; end if;
  select * into card from public.bingo_cards where id = c;
  if not found then raise exception 'Dieses Bingo gibt es nicht mehr.'; end if;
  select m.cells into cells from public.bingo_marks m where m.card_id = c and m.user_id = auth.uid();
  if cells is null then raise exception 'Noch kein Bingo.'; end if;

  for r in 0 .. card.rows - 1 loop
    ok := true;
    for s in 0 .. card.cols - 1 loop
      if not (r * card.cols + s = any(cells)) then ok := false; exit; end if;
    end loop;
    if ok then found_line := true; exit; end if;
  end loop;
  if not found_line then
    for s in 0 .. card.cols - 1 loop
      ok := true;
      for r in 0 .. card.rows - 1 loop
        if not (r * card.cols + s = any(cells)) then ok := false; exit; end if;
      end loop;
      if ok then found_line := true; exit; end if;
    end loop;
  end if;
  if not found_line and card.rows = card.cols and card.rows > 1 then
    ok := true;
    for r in 0 .. card.rows - 1 loop
      if not (r * card.cols + r = any(cells)) then ok := false; exit; end if;
    end loop;
    if not ok then
      ok := true;
      for r in 0 .. card.rows - 1 loop
        if not (r * card.cols + (card.cols - 1 - r) = any(cells)) then ok := false; exit; end if;
      end loop;
    end if;
    found_line := ok;
  end if;
  if not found_line then raise exception 'Noch kein Bingo.'; end if;

  select first || ' ' || last into who from public.profiles where id = auth.uid();
  insert into public.bingo_wins (card_id, user_id, name)
  values (c, auth.uid(), coalesce(who, ''))
  on conflict (card_id, user_id) do nothing
  returning id into new_id;
  return new_id;
end $$;
revoke all on function public.bingo_claim(bigint) from public, anon;
grant execute on function public.bingo_claim(bigint) to authenticated;

-- Neustart: alle Kreuze und Gewinner dieses Bingos löschen
create or replace function public.bingo_restart(c bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.my_role() not in ('dev', 'kapitaen', 'offizier') then
    raise exception 'Nur Leitung, Besitzerin und Developer dürfen das Bingo neu starten.';
  end if;
  delete from public.bingo_marks where card_id = c;
  delete from public.bingo_wins where card_id = c;
  update public.bingo_cards set round = round + 1 where id = c;
end $$;
revoke all on function public.bingo_restart(bigint) from public, anon;
grant execute on function public.bingo_restart(bigint) to authenticated;

-- Prüfung
select
  (select count(*) from pg_policies where tablename = 'bingo_wins') as gewinner_regeln,
  (select count(*) from pg_proc where proname in ('bingo_claim', 'bingo_restart', 'bingo_names_check')) as funktionen,
  (select count(*) from information_schema.columns where table_name = 'bingo_cards' and column_name = 'round') as runde;
