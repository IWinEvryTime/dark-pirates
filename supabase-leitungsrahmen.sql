-- =====================================================================
--  Dark Pirates App: rot schimmernder Profilbild-Rahmen nur für die
--  Leitung und aufwärts (Leitung, Besitzerin, Developer).
--  Nicht kaufbar, wird automatisch freigeschaltet.
-- =====================================================================
alter table public.shop_items drop constraint if exists shop_items_tier_check;
alter table public.shop_items add constraint shop_items_tier_check check (tier in ('standard', 'spezial', 'event', 'dev', 'leitung'));

insert into public.shop_items (id, kind, name, price, tier, event, sort) values
  ('r-leitung', 'rahmen', 'Blutroter Schimmer', 0, 'leitung', null, 0)
on conflict (id) do update set kind = excluded.kind, name = excluded.name, price = excluded.price,
  tier = excluded.tier, event = excluded.event, sort = excluded.sort;

create or replace function public.shop_buy(item text)
returns integer language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); it public.shop_items; c integer;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  select * into it from public.shop_items where id = item;
  if not found then raise exception 'Das gibt es nicht im Shop.'; end if;
  if it.tier = 'dev' then raise exception 'Das gibt es nicht zu kaufen, nur für Developer.'; end if;
  if it.tier = 'leitung' then raise exception 'Das gibt es nicht zu kaufen, nur für die Leitung.'; end if;
  if it.event is not null and not public.event_active(it.event) then raise exception 'Das gibt es gerade nicht, nur während des Events.'; end if;
  if exists (select 1 from public.owned_items where user_id = uid and item_id = item) then raise exception 'Das hast du schon.'; end if;
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  select coins into c from public.wallets where user_id = uid for update;
  if c < it.price then raise exception 'Dafür reichen deine Dublonen noch nicht.'; end if;
  update public.wallets set coins = coins - it.price, updated_at = now() where user_id = uid returning coins into c;
  insert into public.owned_items (user_id, item_id) values (uid, item);
  return c;
end $$;
-- shop_equip braucht keine Änderung: Leitung und Besitzerin dürfen schon alles
-- außer Developer-Sachen anlegen, Developer alles, alle anderen nur Gekauftes.
