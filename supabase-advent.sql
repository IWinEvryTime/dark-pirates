-- =====================================================================
--  Dark Pirates App: Adventskalender mit Belohnungen
--  * Hinter jedem Türchen liegen mit 40 % Wahrscheinlichkeit Dublonen.
--  * Türchen 6 (Nikolaus): exklusiver Titel „Weihnachtswunder“.
--  * Türchen 24 (Heiligabend): exklusiver Rahmen und Banner „Weihnachtswunder“.
--  Die Geschenke kann man nicht kaufen. Man sieht sie erst, wenn man sie hat.
--  Jedes Türchen bringt pro Person und Jahr nur einmal etwas.
-- =====================================================================
alter table public.shop_items drop constraint if exists shop_items_tier_check;
alter table public.shop_items add constraint shop_items_tier_check
  check (tier in ('standard', 'spezial', 'event', 'dev', 'leitung', 'advent'));

insert into public.shop_items (id, kind, name, price, tier, event, sort) values
  ('t-wunder', 'titel',  'Weihnachtswunder', 0, 'advent', null, 0),
  ('r-wunder', 'rahmen', 'Weihnachtswunder', 0, 'advent', null, 0),
  ('b-wunder', 'banner', 'Weihnachtswunder', 0, 'advent', null, 0)
on conflict (id) do update set kind = excluded.kind, name = excluded.name, price = excluded.price,
  tier = excluded.tier, event = excluded.event, sort = excluded.sort;

create table if not exists public.advent_opens (
  user_id uuid not null references public.profiles(id) on delete cascade,
  year integer not null,
  day integer not null check (day between 1 and 24),
  coins integer not null default 0,
  created_at timestamptz not null default now(),
  primary key (user_id, year, day)
);
alter table public.advent_opens enable row level security;
drop policy if exists "advent selbst lesen" on public.advent_opens;
create policy "advent selbst lesen" on public.advent_opens for select using (user_id = auth.uid());

-- Türchen öffnen. Gibt zurück: neu geöffnet?, gefundene Dublonen, neue Geschenke, Kontostand
create or replace function public.advent_open(d integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  t timestamp := now() at time zone 'Europe/Berlin';
  y integer := extract(year from t)::integer;
  found_coins integer := 0;
  gifts text[] := '{}';
  g text;
  c integer;
  r double precision;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if extract(month from t) <> 12 or d < 1 or d > 24 or d > extract(day from t) then
    raise exception 'Dieses Türchen ist noch zu.';
  end if;
  if exists (select 1 from public.advent_opens where user_id = uid and year = y and day = d) then
    return jsonb_build_object('new', false, 'coins', 0, 'gifts', '[]'::jsonb);
  end if;

  -- 40 % Chance auf Dublonen, meistens wenig, selten viel
  r := random();
  if r < 0.40 then
    found_coins := case
      when r < 0.03 then 100 + floor(random() * 51)::integer   --  3 %: 100–150
      when r < 0.12 then 50 + floor(random() * 31)::integer    --  9 %: 50–80
      else 10 + floor(random() * 31)::integer                  -- 28 %: 10–40
    end;
  end if;

  insert into public.advent_opens (user_id, year, day, coins) values (uid, y, d, found_coins);

  if found_coins > 0 then
    insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
    update public.wallets set coins = coins + found_coins, updated_at = now() where user_id = uid;
  end if;

  if d = 6 then gifts := array['t-wunder'];
  elsif d = 24 then gifts := array['r-wunder', 'b-wunder'];
  end if;
  foreach g in array gifts loop
    insert into public.owned_items (user_id, item_id) values (uid, g) on conflict do nothing;
  end loop;

  select coins into c from public.wallets where user_id = uid;
  return jsonb_build_object('new', true, 'coins', found_coins, 'gifts', to_jsonb(gifts), 'balance', c);
end $$;

revoke all on function public.advent_open(integer) from public, anon;
grant execute on function public.advent_open(integer) to authenticated;

-- Kaufen geht nicht für Developer-, Leitungs- und Advents-Sachen
create or replace function public.shop_buy(item text)
returns integer language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); it public.shop_items; c integer;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  select * into it from public.shop_items where id = item;
  if not found then raise exception 'Das gibt es nicht im Shop.'; end if;
  if it.tier = 'dev' then raise exception 'Das gibt es nicht zu kaufen, nur für Developer.'; end if;
  if it.tier = 'leitung' then raise exception 'Das gibt es nicht zu kaufen, nur für die Leitung.'; end if;
  if it.tier = 'advent' then raise exception 'Das gibt es nicht zu kaufen, nur im Adventskalender.'; end if;
  if it.event is not null and not public.event_active(it.event) then raise exception 'Das gibt es gerade nicht, nur während des Events.'; end if;
  if exists (select 1 from public.owned_items where user_id = uid and item_id = item) then raise exception 'Das hast du schon.'; end if;
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  select coins into c from public.wallets where user_id = uid for update;
  if c < it.price then raise exception 'Dafür reichen deine Dublonen noch nicht.'; end if;
  update public.wallets set coins = coins - it.price, updated_at = now() where user_id = uid returning coins into c;
  insert into public.owned_items (user_id, item_id) values (uid, item);
  return c;
end $$;

-- Anlegen: Advents-Geschenke nur, wenn man sie wirklich bekommen hat (auch Leitung und Developer)
create or replace function public.shop_equip(k text, item text)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r text := public.my_role();
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if k not in ('titel', 'rahmen', 'banner') then raise exception 'Ungültig'; end if;
  if item is not null and not (
    exists (select 1 from public.owned_items o join public.shop_items i on i.id = o.item_id
            where o.user_id = uid and o.item_id = item and i.kind = k)
    or (r = 'dev' and exists (select 1 from public.shop_items i
            where i.id = item and i.kind = k and i.tier <> 'advent'))
    or (r in ('kapitaen', 'offizier') and exists (select 1 from public.shop_items i
            where i.id = item and i.kind = k and i.tier not in ('dev', 'advent')))
  ) then
    raise exception 'Das gehört dir noch nicht.';
  end if;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  execute format('update public.equipped set %I = $1 where user_id = $2', k) using item, uid;
end $$;
