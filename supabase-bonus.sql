-- =====================================================================
--  Dark Pirates App: neue Shop-Preise + Dublonen-Bonus
--  Standard (schlicht, ohne Leuchten/Bewegung): günstig.
--  Spezial (leuchtet, bewegt sich, dreht sich): teuer, dauert Wochen.
--  Bonus pro Vergabe höchstens: Reitlehrerin 150, Leitung 300,
--  Besitzerin 750, Developer unbegrenzt.
-- =====================================================================

-- ---------- Shop: Preise und neue Standard-Sachen ----------
insert into public.shop_items (id, kind, name, price, tier, event, sort) values
  ('t-landratte',   'titel',  'Landratte',                    25,   'standard', null, 10),
  ('t-moewe',       'titel',  'Möwenschreck',                 30,   'standard', null, 12),
  ('t-sturmvogel',  'titel',  'Sturmvogel',                   40,   'standard', null, 14),
  ('t-seebaer',     'titel',  'Seebär',                       45,   'standard', null, 20),
  ('t-kompass',     'titel',  'Kompassnadel',                 50,   'standard', null, 30),
  ('t-sturmfest',   'titel',  'Sturmfest',                    60,   'standard', null, 40),
  ('t-schrecken',   'titel',  'Schrecken der Sieben Meere',   6000, 'spezial',  null, 50),
  ('t-geist',       'titel',  'Geisterkapitän',               8000, 'spezial',  null, 60),
  ('t-legende',     'titel',  'Legende von Jorvik',           10000, 'spezial',  null, 70),
  ('t-weihnacht',   'titel',  'Weihnachtspirat',              300,  'event', 'weihnachten', 80),
  ('t-halloween',   'titel',  'Kürbiskapitän',                300,  'event', 'halloween',   81),
  ('t-ostern',      'titel',  'Eierjäger',                    300,  'event', 'ostern',      82),
  ('t-valentin',    'titel',  'Herzensbrecher',               300,  'event', 'valentin',    83),
  ('t-sommer',      'titel',  'Inselkind',                    300,  'event', 'sommer',      84),

  ('r-kupfer',      'rahmen', 'Kupferring',                   40,   'standard', null, 5),
  ('r-rubin',       'rahmen', 'Rubinring',                    50,   'standard', null, 6),
  ('r-ebenholz',    'rahmen', 'Ebenholz',                     50,   'standard', null, 7),
  ('r-elfenbein',   'rahmen', 'Elfenbein',                    60,   'standard', null, 8),
  ('r-silber',      'rahmen', 'Silberring',                   60,   'standard', null, 10),
  ('r-seil',        'rahmen', 'Tauwerk',                      70,   'standard', null, 20),
  ('r-gold',        'rahmen', 'Goldring',                     90,   'standard', null, 30),
  ('r-flamme',      'rahmen', 'Flammenring',                  9000, 'spezial',  null, 40),
  ('r-sterne',      'rahmen', 'Sternenstaub',                 12000, 'spezial',  null, 50),
  ('r-weihnacht',   'rahmen', 'Zuckerstange',                 3000, 'event', 'weihnachten', 60),
  ('r-halloween',   'rahmen', 'Kürbisglut',                   3000, 'event', 'halloween',   61),
  ('r-ostern',      'rahmen', 'Frühlingskranz',               400,  'event', 'ostern',      62),
  ('r-valentin',    'rahmen', 'Herzschlag',                   2000, 'event', 'valentin',    63),
  ('r-sommer',      'rahmen', 'Meeresblau',                   3000, 'event', 'sommer',      64),

  ('b-rot',         'banner', 'Rote Linie',                   50,   'standard', null, 5),
  ('b-nacht',       'banner', 'Nachtschwarz',                 60,   'standard', null, 6),
  ('b-seil',        'banner', 'Seilrand',                     70,   'standard', null, 10),
  ('b-silber',      'banner', 'Silberkante',                  80,   'standard', null, 15),
  ('b-holz',        'banner', 'Schiffsplanken',               100,  'standard', null, 20),
  ('b-gold',        'banner', 'Goldkante',                    120,  'standard', null, 30),
  ('b-blutmond',    'banner', 'Blutmond',                     10000, 'spezial',  null, 40),
  ('b-polar',       'banner', 'Polarlicht',                   15000, 'spezial',  null, 50),
  ('b-weihnacht',   'banner', 'Lichterkette',                 3500, 'event', 'weihnachten', 60),
  ('b-halloween',   'banner', 'Spinnennetz',                  500,  'event', 'halloween',   61),
  ('b-ostern',      'banner', 'Blumenwiese',                  500,  'event', 'ostern',      62),
  ('b-valentin',    'banner', 'Rosenband',                    500,  'event', 'valentin',    63),
  ('b-sommer',      'banner', 'Strandwelle',                  500,  'event', 'sommer',      64)
on conflict (id) do update set kind = excluded.kind, name = excluded.name, price = excluded.price,
  tier = excluded.tier, event = excluded.event, sort = excluded.sort;

-- ---------- Bonus ----------
create table if not exists public.coin_bonuses (
  id bigint generated always as identity primary key,
  giver uuid not null references public.profiles(id) on delete cascade,
  target uuid not null references public.profiles(id) on delete cascade,
  amount integer not null check (amount > 0),
  reason text not null check (char_length(btrim(reason)) between 2 and 200),
  seen boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists coin_bonuses_target_idx on public.coin_bonuses (target, seen);

alter table public.coin_bonuses enable row level security;

create or replace function public.bonus_limit()
returns integer language sql stable security definer set search_path = public as $$
  select case public.my_role()
    when 'dev' then 1000000
    when 'kapitaen' then 750
    when 'offizier' then 300
    when 'reitlehrerin' then 150
    else 0 end
$$;

drop policy if exists "Boni sehen" on public.coin_bonuses;
create policy "Boni sehen" on public.coin_bonuses for select to authenticated
  using (target = auth.uid() or public.bonus_limit() > 0);

revoke all on public.coin_bonuses from anon, authenticated;
grant select on public.coin_bonuses to authenticated;

create or replace function public.give_bonus(t uuid, amt integer, why text)
returns integer language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); lim integer := public.bonus_limit(); c integer;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if lim <= 0 then raise exception 'Du darfst keine Boni vergeben.'; end if;
  if amt is null or amt < 1 then raise exception 'Bitte eine Anzahl Dublonen eingeben.'; end if;
  if amt > lim then raise exception 'Du darfst höchstens % Dublonen auf einmal vergeben.', lim; end if;
  if t = uid and public.my_role() <> 'dev' then raise exception 'Dir selbst kannst du keinen Bonus geben.'; end if;
  if not exists (select 1 from public.profiles where id = t) then raise exception 'Dieses Mitglied gibt es nicht.'; end if;
  if why is null or char_length(btrim(why)) < 2 then raise exception 'Bitte einen Grund angeben.'; end if;
  insert into public.coin_bonuses (giver, target, amount, reason) values (uid, t, amt, left(btrim(why), 200));
  insert into public.wallets (user_id, coins) values (t, 50) on conflict (user_id) do nothing;
  update public.wallets set coins = coins + amt, updated_at = now() where user_id = t returning coins into c;
  return c;
end $$;

create or replace function public.bonus_seen(b bigint)
returns void language sql security definer set search_path = public as $$
  update public.coin_bonuses set seen = true where id = b and target = auth.uid()
$$;

revoke all on function public.bonus_limit(), public.give_bonus(uuid, integer, text), public.bonus_seen(bigint) from public, anon;
grant execute on function public.bonus_limit(), public.give_bonus(uuid, integer, text), public.bonus_seen(bigint) to authenticated;

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'coin_bonuses') then
    alter publication supabase_realtime add table public.coin_bonuses;
  end if;
end $$;
