-- =====================================================================
--  Dark Pirates App: Schwierigkeitsgrade + mehr Shop-Sachen
--  Spiele: kanone / kanone-m / kanone-s und regen / regen-m / regen-s.
--  Jede Stufe hat eine eigene Rangliste. Das Tageslimit (120) und die
--  Mindestpause gelten pro Spiel, egal welche Stufe.
-- =====================================================================

create or replace function public.game_finish(g text, s integer)
returns json language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  base text := split_part(g, '-', 1);
  sc integer; rw integer; today_sum integer; last_at timestamptz; min_gap interval; cap constant int := 120;
  coins_now integer; dstart timestamptz;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if not exists (select 1 from public.profiles where id = uid) then raise exception 'Kein Profil'; end if;
  case g
    when 'kanone'   then sc := least(greatest(s, 0), 60);   rw := least(sc, 35);              min_gap := interval '25 seconds';
    when 'kanone-m' then sc := least(greatest(s, 0), 60);   rw := least(sc * 5 / 4, 40);      min_gap := interval '25 seconds';
    when 'kanone-s' then sc := least(greatest(s, 0), 60);   rw := least(sc * 3 / 2, 45);      min_gap := interval '25 seconds';
    when 'rennen'   then sc := least(greatest(s, 0), 4000); rw := least(sc / 40, 40);         min_gap := interval '4 seconds';
    when 'regen'    then sc := least(greatest(s, 0), 500);  rw := least(sc / 8, 40);          min_gap := interval '10 seconds';
    when 'regen-m'  then sc := least(greatest(s, 0), 500);  rw := least(sc / 7, 45);          min_gap := interval '10 seconds';
    when 'regen-s'  then sc := least(greatest(s, 0), 500);  rw := least(sc / 6, 50);          min_gap := interval '10 seconds';
    when 'schatz'   then sc := least(greatest(s, 8), 99);   rw := greatest(10, 34 - (sc - 8) * 2); min_gap := interval '10 seconds';
    when 'quiz'     then sc := least(greatest(s, 0), 8);    rw := sc * 3;                     min_gap := interval '15 seconds';
    else raise exception 'Unbekanntes Spiel';
  end case;
  select max(created_at) into last_at from public.game_scores where user_id = uid and split_part(game, '-', 1) = base;
  if last_at is not null and last_at > now() - min_gap then
    raise exception 'Nicht so schnell, Pirat! Warte kurz.';
  end if;
  dstart := (date_trunc('day', now() at time zone 'Europe/Berlin')) at time zone 'Europe/Berlin';
  select coalesce(sum(reward), 0) into today_sum from public.game_scores
    where user_id = uid and split_part(game, '-', 1) = base and created_at >= dstart;
  rw := greatest(0, least(rw, cap - today_sum));
  insert into public.game_scores (user_id, game, score, reward) values (uid, g, sc, rw);
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  update public.wallets set coins = coins + rw, updated_at = now() where user_id = uid returning coins into coins_now;
  return json_build_object('reward', rw, 'coins', coins_now, 'score', sc, 'today', today_sum + rw, 'cap', cap);
end $$;

create or replace function public.game_board(g text)
returns table (user_id uuid, best integer) language sql stable security definer set search_path = public as $$
  select s.user_id, max(s.score) as best
  from public.game_scores s join public.profiles p on p.id = s.user_id
  where s.game = g and g in ('kanone', 'kanone-m', 'kanone-s', 'rennen', 'regen', 'regen-m', 'regen-s')
    and (coalesce(p.shadow, false) = false or p.id = auth.uid())
  group by s.user_id
  order by 2 desc
  limit 10
$$;

-- ---------- Neue Shop-Sachen ----------
insert into public.shop_items (id, kind, name, price, tier, event, sort) values
  -- Titel Standard
  ('t-sonnenschein', 'titel', 'Sonnenschein',          30,    'standard', null, 0),
  ('t-chaos',        'titel', 'Kleines Chaos',         30,    'standard', null, 0),
  ('t-nachteule',    'titel', 'Nachteule',             35,    'standard', null, 0),
  ('t-kaffee',       'titel', 'Kaffeejunkie',          35,    'standard', null, 0),
  ('t-sterngucker',  'titel', 'Sternengucker',         40,    'standard', null, 0),
  ('t-wirbelwind',   'titel', 'Wirbelwind',            40,    'standard', null, 0),
  ('t-huf',          'titel', 'Hufgeflüster',          45,    'standard', null, 0),
  ('t-galopp',       'titel', 'Im Galopp',             45,    'standard', null, 0),
  ('t-stall',        'titel', 'Stallgeflüster',        50,    'standard', null, 0),
  ('t-schatzprofi',  'titel', 'Schatzsuche-Profi',     55,    'standard', null, 0),
  ('t-bummler',      'titel', 'Weltenbummler',         60,    'standard', null, 0),
  -- Titel Spezial
  ('t-drache',       'titel', 'Drachenreiter',         7000,  'spezial',  null, 0),
  ('t-sturm',        'titel', 'Sturmbringer',          7500,  'spezial',  null, 0),
  ('t-seele',        'titel', 'Seelenreiter',          8000,  'spezial',  null, 0),
  ('t-kraken',       'titel', 'Bezwinger des Kraken',  8500,  'spezial',  null, 0),
  ('t-unbesiegbar',  'titel', 'Unbesiegbar',           9000,  'spezial',  null, 0),
  ('t-phoenix',      'titel', 'Phönix',                9500,  'spezial',  null, 0),
  ('t-lebend',       'titel', 'Lebende Legende',       12000, 'spezial',  null, 0),
  -- Rahmen Standard
  ('r-holz',         'rahmen', 'Treibholz',            45,    'standard', null, 0),
  ('r-rose',         'rahmen', 'Rosenquarz',           55,    'standard', null, 0),
  ('r-smaragd',      'rahmen', 'Smaragdring',          60,    'standard', null, 0),
  ('r-saphir',       'rahmen', 'Saphirring',           60,    'standard', null, 0),
  ('r-amethyst',     'rahmen', 'Amethystring',         60,    'standard', null, 0),
  ('r-club',         'rahmen', 'Club-Farben',          75,    'standard', null, 0),
  ('r-schwarzgold',  'rahmen', 'Schwarz-Gold',         80,    'standard', null, 0),
  ('r-kette',        'rahmen', 'Ankerkette',           85,    'standard', null, 0),
  -- Rahmen Spezial
  ('r-eis',          'rahmen', 'Eiskristall',          8000,  'spezial',  null, 0),
  ('r-lava',         'rahmen', 'Lava',                 8500,  'spezial',  null, 0),
  ('r-blitz',        'rahmen', 'Gewitter',             9500,  'spezial',  null, 0),
  ('r-regenbogen',   'rahmen', 'Regenbogen',           10000, 'spezial',  null, 0),
  ('r-galaxie',      'rahmen', 'Galaxie',              11000, 'spezial',  null, 0),
  ('r-krone',        'rahmen', 'Königsgold',           14000, 'spezial',  null, 0),
  -- Banner Standard
  ('b-punkte',       'banner', 'Gepunktet',            55,    'standard', null, 0),
  ('b-wald',         'banner', 'Waldgrün',             60,    'standard', null, 0),
  ('b-ozean',        'banner', 'Ozeanblau',            60,    'standard', null, 0),
  ('b-lavendel',     'banner', 'Lavendel',             60,    'standard', null, 0),
  ('b-doppel',       'banner', 'Doppellinie',          70,    'standard', null, 0),
  ('b-club',         'banner', 'Club-Farben',          100,   'standard', null, 0),
  ('b-streifen',     'banner', 'Matrosenstreifen',     110,   'standard', null, 0),
  ('b-karte',        'banner', 'Schatzkarte',          120,   'standard', null, 0),
  -- Banner Spezial
  ('b-gewitter',     'banner', 'Gewitter',             10000, 'spezial',  null, 0),
  ('b-feuer',        'banner', 'Flammenmeer',          11000, 'spezial',  null, 0),
  ('b-tiefsee',      'banner', 'Tiefsee',              11000, 'spezial',  null, 0),
  ('b-sternhimmel',  'banner', 'Sternenhimmel',        12000, 'spezial',  null, 0),
  ('b-regenbogen',   'banner', 'Regenbogenrand',       13000, 'spezial',  null, 0)
on conflict (id) do update set kind = excluded.kind, name = excluded.name, price = excluded.price,
  tier = excluded.tier, event = excluded.event;

-- Standard und Spezial nach Preis sortieren (Event-Sachen bleiben wie sie sind)
update public.shop_items set sort = price where tier in ('standard', 'spezial');
