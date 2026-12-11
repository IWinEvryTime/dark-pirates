-- =====================================================================
--  Dark Pirates App: exklusiver Developer-Banner
--  Nicht kaufbar. Wer die Rolle Developer hat, darf ihn automatisch anlegen.
-- =====================================================================
alter table public.shop_items drop constraint if exists shop_items_tier_check;
alter table public.shop_items add constraint shop_items_tier_check check (tier in ('standard', 'spezial', 'event', 'dev'));

insert into public.shop_items (id, kind, name, price, tier, event, sort) values
  ('b-dev', 'banner', 'Developer-Inferno', 0, 'dev', null, 0)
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
  if item is not null and not (
    exists (select 1 from public.owned_items o join public.shop_items i on i.id = o.item_id
            where o.user_id = uid and o.item_id = item and i.kind = k)
    or (public.my_role() = 'dev' and exists (select 1 from public.shop_items i where i.id = item and i.kind = k and i.tier = 'dev'))
  ) then
    raise exception 'Das gehört dir noch nicht.';
  end if;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  execute format('update public.equipped set %I = $1 where user_id = $2', k) using item, uid;
end $$;
