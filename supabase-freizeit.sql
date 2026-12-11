-- =====================================================================
--  Dark Pirates App: Freizeit (Minispiele, Piraten-Dublonen, Shop)
--  Dublonen gibt es nur über die Server-Funktionen: niemand kann sich
--  selbst Dublonen eintragen. Pro Spiel und Tag gibt es höchstens 120.
-- =====================================================================

-- ---------- Tabellen ----------
create table if not exists public.wallets (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  coins integer not null default 50 check (coins >= 0),
  updated_at timestamptz not null default now()
);

create table if not exists public.game_scores (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  game text not null,
  score integer not null,
  reward integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists game_scores_game_idx on public.game_scores (game, score);
create index if not exists game_scores_user_idx on public.game_scores (user_id, game, created_at desc);

create table if not exists public.shop_items (
  id text primary key,
  kind text not null check (kind in ('titel', 'rahmen', 'banner')),
  name text not null,
  price integer not null check (price >= 0),
  tier text not null check (tier in ('standard', 'spezial', 'event')),
  event text check (event in ('weihnachten', 'halloween', 'ostern', 'valentin', 'sommer')),
  sort integer not null default 0
);

create table if not exists public.owned_items (
  user_id uuid not null references public.profiles(id) on delete cascade,
  item_id text not null references public.shop_items(id) on delete cascade,
  bought_at timestamptz not null default now(),
  primary key (user_id, item_id)
);

create table if not exists public.equipped (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  titel text references public.shop_items(id) on delete set null,
  rahmen text references public.shop_items(id) on delete set null,
  banner text references public.shop_items(id) on delete set null
);

-- ---------- Rechte: lesen ja, schreiben nur über Funktionen ----------
alter table public.wallets enable row level security;
alter table public.game_scores enable row level security;
alter table public.shop_items enable row level security;
alter table public.owned_items enable row level security;
alter table public.equipped enable row level security;

drop policy if exists "Eigene Dublonen" on public.wallets;
create policy "Eigene Dublonen" on public.wallets for select to authenticated using (user_id = auth.uid());
drop policy if exists "Eigene Spiele" on public.game_scores;
create policy "Eigene Spiele" on public.game_scores for select to authenticated using (user_id = auth.uid());
drop policy if exists "Shop ansehen" on public.shop_items;
create policy "Shop ansehen" on public.shop_items for select to authenticated using (true);
drop policy if exists "Eigene Sachen" on public.owned_items;
create policy "Eigene Sachen" on public.owned_items for select to authenticated using (user_id = auth.uid());
drop policy if exists "Ausstattung sehen" on public.equipped;
create policy "Ausstattung sehen" on public.equipped for select to authenticated using (true);

revoke all on public.wallets, public.game_scores, public.shop_items, public.owned_items, public.equipped from anon, authenticated;
grant select on public.wallets, public.game_scores, public.shop_items, public.owned_items, public.equipped to authenticated;

-- ---------- Event-Zeiten (deutsche Zeit) ----------
create or replace function public.easter_date(y integer)
returns date language plpgsql immutable as $$
declare a int; b int; c int; d int; e int; f int; g int; h int; i int; k int; l int; m int; mo int; dy int;
begin
  a := y % 19; b := y / 100; c := y % 100; d := b / 4; e := b % 4;
  f := (b + 8) / 25; g := (b - f + 1) / 3; h := (19 * a + b - d - g + 15) % 30;
  i := c / 4; k := c % 4; l := (32 + 2 * e + 2 * i - h - k) % 7; m := (a + 11 * h + 22 * l) / 451;
  mo := (h + l - 7 * m + 114) / 31; dy := ((h + l - 7 * m + 114) % 31) + 1;
  return make_date(y, mo, dy);
end $$;

create or replace function public.event_active(ev text)
returns boolean language plpgsql stable as $$
declare d date := (now() at time zone 'Europe/Berlin')::date; y int := extract(year from (now() at time zone 'Europe/Berlin'))::int; md int;
begin
  md := extract(month from d)::int * 100 + extract(day from d)::int;
  return case ev
    when 'weihnachten' then md between 1201 and 1231
    when 'halloween'   then md between 1010 and 1105
    when 'valentin'    then md between 201 and 215
    when 'sommer'      then md between 621 and 831
    when 'ostern'      then d between public.easter_date(y) - 21 and public.easter_date(y) + 7
    else false end;
end $$;

create or replace function public.active_events()
returns text[] language sql stable as $$
  select coalesce(array_agg(e), '{}') from unnest(array['weihnachten', 'halloween', 'ostern', 'valentin', 'sommer']) e where public.event_active(e)
$$;

-- ---------- Spiel beenden: Punkte speichern, Dublonen gutschreiben ----------
create or replace function public.game_finish(g text, s integer)
returns json language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  sc integer; rw integer; today_sum integer; last_at timestamptz; min_gap interval; cap constant int := 120;
  coins_now integer; dstart timestamptz;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if not exists (select 1 from public.profiles where id = uid) then raise exception 'Kein Profil'; end if;
  -- Punkte auf erreichbare Werte begrenzen und Belohnung berechnen
  case g
    when 'kanone' then sc := least(greatest(s, 0), 60);   rw := least(sc, 35);              min_gap := interval '25 seconds';
    when 'rennen' then sc := least(greatest(s, 0), 4000); rw := least(sc / 40, 40);         min_gap := interval '4 seconds';
    when 'regen'  then sc := least(greatest(s, 0), 500);  rw := least(sc / 8, 40);          min_gap := interval '10 seconds';
    when 'schatz' then sc := least(greatest(s, 8), 99);   rw := greatest(10, 34 - (sc - 8) * 2); min_gap := interval '10 seconds';
    when 'quiz'   then sc := least(greatest(s, 0), 8);    rw := sc * 3;                     min_gap := interval '15 seconds';
    else raise exception 'Unbekanntes Spiel';
  end case;
  select max(created_at) into last_at from public.game_scores where user_id = uid and game = g;
  if last_at is not null and last_at > now() - min_gap then
    raise exception 'Nicht so schnell, Pirat! Warte kurz.';
  end if;
  dstart := (date_trunc('day', now() at time zone 'Europe/Berlin')) at time zone 'Europe/Berlin';
  select coalesce(sum(reward), 0) into today_sum from public.game_scores where user_id = uid and game = g and created_at >= dstart;
  rw := greatest(0, least(rw, cap - today_sum));
  insert into public.game_scores (user_id, game, score, reward) values (uid, g, sc, rw);
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  update public.wallets set coins = coins + rw, updated_at = now() where user_id = uid returning coins into coins_now;
  return json_build_object('reward', rw, 'coins', coins_now, 'score', sc, 'today', today_sum + rw, 'cap', cap);
end $$;

-- ---------- Rangliste: bester Wert pro Person ----------
create or replace function public.game_board(g text)
returns table (user_id uuid, best integer) language sql stable security definer set search_path = public as $$
  select s.user_id, case when g = 'schatz' then min(s.score) else max(s.score) end as best
  from public.game_scores s join public.profiles p on p.id = s.user_id
  where s.game = g and g in ('kanone', 'rennen', 'regen')
    and (coalesce(p.shadow, false) = false or p.id = auth.uid())
  group by s.user_id
  order by 2 desc
  limit 10
$$;

-- ---------- Shop ----------
create or replace function public.shop_buy(item text)
returns integer language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); it public.shop_items; c integer;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  select * into it from public.shop_items where id = item;
  if not found then raise exception 'Das gibt es nicht im Shop.'; end if;
  if it.event is not null and not public.event_active(it.event) then raise exception 'Das gibt es gerade nicht, nur während des Events.'; end if;
  if exists (select 1 from public.owned_items where user_id = uid and item_id = item) then raise exception 'Das hast du schon.'; end if;
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  select coins into c from public.wallets where user_id = uid for update;
  if c < it.price then raise exception 'Dafür reichen deine Dublonen noch nicht.'; end if;
  update public.wallets set coins = coins - it.price, updated_at = now() where user_id = uid returning coins into c;
  insert into public.owned_items (user_id, item_id) values (uid, item);
  return c;
end $$;

create or replace function public.shop_equip(k text, item text)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if k not in ('titel', 'rahmen', 'banner') then raise exception 'Ungültig'; end if;
  if item is not null and not exists (
    select 1 from public.owned_items o join public.shop_items i on i.id = o.item_id
    where o.user_id = uid and o.item_id = item and i.kind = k) then
    raise exception 'Das gehört dir noch nicht.';
  end if;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  execute format('update public.equipped set %I = $1 where user_id = $2', k) using item, uid;
end $$;

revoke all on function public.game_finish(text, integer), public.game_board(text), public.shop_buy(text),
  public.shop_equip(text, text), public.event_active(text), public.easter_date(integer), public.active_events() from public, anon;
grant execute on function public.game_finish(text, integer), public.game_board(text), public.shop_buy(text),
  public.shop_equip(text, text), public.event_active(text), public.easter_date(integer), public.active_events() to authenticated;

-- ---------- Shop-Sortiment (Prototypen) ----------
insert into public.shop_items (id, kind, name, price, tier, event, sort) values
  ('t-landratte',   'titel',  'Landratte',                    30,  'standard', null, 10),
  ('t-seebaer',     'titel',  'Seebär',                       60,  'standard', null, 20),
  ('t-kompass',     'titel',  'Kompassnadel',                 80,  'standard', null, 30),
  ('t-sturmfest',   'titel',  'Sturmfest',                    100, 'standard', null, 40),
  ('t-schrecken',   'titel',  'Schrecken der Sieben Meere',   600, 'spezial',  null, 50),
  ('t-geist',       'titel',  'Geisterkapitän',               800, 'spezial',  null, 60),
  ('t-legende',     'titel',  'Legende von Jorvik',           1000,'spezial',  null, 70),
  ('t-weihnacht',   'titel',  'Weihnachtspirat',              250, 'event', 'weihnachten', 80),
  ('t-halloween',   'titel',  'Kürbiskapitän',                250, 'event', 'halloween',   81),
  ('t-ostern',      'titel',  'Eierjäger',                    250, 'event', 'ostern',      82),
  ('t-valentin',    'titel',  'Herzensbrecher',               250, 'event', 'valentin',    83),
  ('t-sommer',      'titel',  'Inselkind',                    250, 'event', 'sommer',      84),

  ('r-silber',      'rahmen', 'Silberring',                   60,  'standard', null, 10),
  ('r-seil',        'rahmen', 'Tauwerk',                      100, 'standard', null, 20),
  ('r-gold',        'rahmen', 'Goldring',                     120, 'standard', null, 30),
  ('r-flamme',      'rahmen', 'Flammenring',                  700, 'spezial',  null, 40),
  ('r-sterne',      'rahmen', 'Sternenstaub',                 900, 'spezial',  null, 50),
  ('r-weihnacht',   'rahmen', 'Zuckerstange',                 300, 'event', 'weihnachten', 60),
  ('r-halloween',   'rahmen', 'Kürbisglut',                   300, 'event', 'halloween',   61),
  ('r-ostern',      'rahmen', 'Frühlingskranz',               300, 'event', 'ostern',      62),
  ('r-valentin',    'rahmen', 'Herzschlag',                   300, 'event', 'valentin',    63),
  ('r-sommer',      'rahmen', 'Meeresblau',                   300, 'event', 'sommer',      64),

  ('b-seil',        'banner', 'Seilrand',                     80,  'standard', null, 10),
  ('b-holz',        'banner', 'Schiffsplanken',               120, 'standard', null, 20),
  ('b-gold',        'banner', 'Goldkante',                    150, 'standard', null, 30),
  ('b-blutmond',    'banner', 'Blutmond',                     800, 'spezial',  null, 40),
  ('b-polar',       'banner', 'Polarlicht',                   1000,'spezial',  null, 50),
  ('b-weihnacht',   'banner', 'Lichterkette',                 350, 'event', 'weihnachten', 60),
  ('b-halloween',   'banner', 'Spinnennetz',                  350, 'event', 'halloween',   61),
  ('b-ostern',      'banner', 'Blumenwiese',                  350, 'event', 'ostern',      62),
  ('b-valentin',    'banner', 'Rosenband',                    350, 'event', 'valentin',    63),
  ('b-sommer',      'banner', 'Strandwelle',                  350, 'event', 'sommer',      64)
on conflict (id) do update set kind = excluded.kind, name = excluded.name, price = excluded.price,
  tier = excluded.tier, event = excluded.event, sort = excluded.sort;

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'equipped') then
    alter publication supabase_realtime add table public.equipped;
  end if;
end $$;
