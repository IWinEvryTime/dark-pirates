-- =====================================================================
--  Dark Pirates App: Foto-Bingo, Gewinner prüfen
--  * Beim Gewinn wird das Bingo-Feld der Person gespeichert, damit es
--    alle sehen können.
--  * Leitung und höher können es als richtig bestätigen oder Fehler
--    darin korrigieren. Ist danach keine Reihe mehr voll, ist der
--    Gewinn weg.
-- =====================================================================

alter table public.bingo_wins add column if not exists cells int[] not null default '{}';
alter table public.bingo_wins add column if not exists names jsonb not null default '{}'::jsonb;
alter table public.bingo_wins add column if not exists status text not null default 'offen';
alter table public.bingo_wins add column if not exists checked_name text;
alter table public.bingo_wins add column if not exists checked_at timestamptz;
alter table public.bingo_wins drop constraint if exists bingo_wins_status_check;
alter table public.bingo_wins add constraint bingo_wins_status_check check (status in ('offen', 'bestaetigt', 'korrigiert'));

-- Hilfsfunktion: hat diese Auswahl eine volle Reihe, Spalte oder Diagonale?
create or replace function public.bingo_has_line(card public.bingo_cards, cells int[])
returns boolean language plpgsql immutable as $$
declare r int; s int; ok boolean;
begin
  for r in 0 .. card.rows - 1 loop
    ok := true;
    for s in 0 .. card.cols - 1 loop
      if not (r * card.cols + s = any(cells)) then ok := false; exit; end if;
    end loop;
    if ok then return true; end if;
  end loop;
  for s in 0 .. card.cols - 1 loop
    ok := true;
    for r in 0 .. card.rows - 1 loop
      if not (r * card.cols + s = any(cells)) then ok := false; exit; end if;
    end loop;
    if ok then return true; end if;
  end loop;
  if card.rows = card.cols and card.rows > 1 then
    ok := true;
    for r in 0 .. card.rows - 1 loop
      if not (r * card.cols + r = any(cells)) then ok := false; exit; end if;
    end loop;
    if ok then return true; end if;
    ok := true;
    for r in 0 .. card.rows - 1 loop
      if not (r * card.cols + (card.cols - 1 - r) = any(cells)) then ok := false; exit; end if;
    end loop;
    if ok then return true; end if;
  end if;
  return false;
end $$;

-- Bingo melden: jetzt mit gespeichertem Feld
create or replace function public.bingo_claim(c bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  card public.bingo_cards;
  m public.bingo_marks;
  who text; new_id bigint;
begin
  if public.my_role() = '' then raise exception 'Nur für Crew-Mitglieder.'; end if;
  select * into card from public.bingo_cards where id = c;
  if not found then raise exception 'Dieses Bingo gibt es nicht mehr.'; end if;
  select * into m from public.bingo_marks where card_id = c and user_id = auth.uid();
  if not found or not public.bingo_has_line(card, m.cells) then raise exception 'Noch kein Bingo.'; end if;
  select first || ' ' || last into who from public.profiles where id = auth.uid();
  insert into public.bingo_wins (card_id, user_id, name, cells, names)
  values (c, auth.uid(), coalesce(who, ''), m.cells, m.names)
  on conflict (card_id, user_id) do nothing
  returning id into new_id;
  return new_id;
end $$;
revoke all on function public.bingo_claim(bigint) from public, anon;
grant execute on function public.bingo_claim(bigint) to authenticated;

-- Als richtig bestätigen
create or replace function public.bingo_accept(w bigint)
returns void language plpgsql security definer set search_path = public as $$
declare who text;
begin
  if public.my_role() not in ('dev', 'kapitaen', 'offizier') then
    raise exception 'Nur Leitung, Besitzerin und Developer dürfen Bingos bestätigen.';
  end if;
  select first || ' ' || last into who from public.profiles where id = auth.uid();
  update public.bingo_wins set status = 'bestaetigt', checked_name = who, checked_at = now() where id = w;
  if not found then raise exception 'Diesen Gewinn gibt es nicht mehr.'; end if;
end $$;
revoke all on function public.bingo_accept(bigint) from public, anon;
grant execute on function public.bingo_accept(bigint) to authenticated;

-- Fehler korrigieren: ändert das Bingo der Person. Gibt zurück, ob es noch ein Bingo ist.
create or replace function public.bingo_fix(w bigint, new_cells int[], new_names jsonb)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  win public.bingo_wins;
  card public.bingo_cards;
  who text; still boolean;
begin
  if public.my_role() not in ('dev', 'kapitaen', 'offizier') then
    raise exception 'Nur Leitung, Besitzerin und Developer dürfen Bingos korrigieren.';
  end if;
  select * into win from public.bingo_wins where id = w;
  if not found then raise exception 'Diesen Gewinn gibt es nicht mehr.'; end if;
  select * into card from public.bingo_cards where id = win.card_id;
  new_cells := coalesce(new_cells, '{}');
  new_names := coalesce(new_names, '{}'::jsonb);
  if exists (select 1 from unnest(new_cells) x where x < 0 or x >= card.rows * card.cols) then
    raise exception 'Ungültiges Feld.';
  end if;
  if jsonb_typeof(new_names) <> 'object' then raise exception 'Ungültige Namen.'; end if;
  if exists (select 1 from jsonb_each_text(new_names) where char_length(value) > 30) then
    raise exception 'Ein Name ist zu lang (höchstens 30 Zeichen).';
  end if;

  insert into public.bingo_marks (card_id, user_id, cells, names, updated_at)
  values (win.card_id, win.user_id, new_cells, new_names, now())
  on conflict (card_id, user_id) do update set cells = excluded.cells, names = excluded.names, updated_at = now();

  still := public.bingo_has_line(card, new_cells);
  if still then
    select first || ' ' || last into who from public.profiles where id = auth.uid();
    update public.bingo_wins set cells = new_cells, names = new_names, status = 'korrigiert',
      checked_name = who, checked_at = now() where id = w;
  else
    delete from public.bingo_wins where id = w;
  end if;
  return still;
end $$;
revoke all on function public.bingo_fix(bigint, int[], jsonb) from public, anon;
grant execute on function public.bingo_fix(bigint, int[], jsonb) to authenticated;

-- Prüfung
select
  (select count(*) from information_schema.columns where table_name = 'bingo_wins' and column_name in ('cells', 'names', 'status', 'checked_name', 'checked_at')) as neue_spalten,
  (select count(*) from pg_proc where proname in ('bingo_has_line', 'bingo_claim', 'bingo_accept', 'bingo_fix')) as funktionen;
