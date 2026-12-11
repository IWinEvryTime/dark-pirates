-- =====================================================================
--  Dark Pirates App: Besitzerin (kapitaen) und Leitung (offizier)
--  bekommen im Shop wie Developer alles kostenlos.
--  Developer-Sachen (Stufe 'dev') bleiben nur für Developer.
-- =====================================================================

create or replace function public.shop_equip(k text, item text)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r text := public.my_role();
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if k not in ('titel', 'rahmen', 'banner') then raise exception 'Ungültig'; end if;
  if item is not null and not (
    exists (select 1 from public.owned_items o join public.shop_items i on i.id = o.item_id
            where o.user_id = uid and o.item_id = item and i.kind = k)
    or (r = 'dev' and exists (select 1 from public.shop_items i where i.id = item and i.kind = k))
    or (r in ('kapitaen', 'offizier') and exists (select 1 from public.shop_items i
            where i.id = item and i.kind = k and i.tier <> 'dev'))
  ) then
    raise exception 'Das gehört dir noch nicht.';
  end if;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  execute format('update public.equipped set %I = $1 where user_id = $2', k) using item, uid;
end $$;
