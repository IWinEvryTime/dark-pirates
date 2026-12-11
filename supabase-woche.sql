-- =====================================================================
--  Dark Pirates App: Developer bekommen alles gratis,
--  Spiel-Ranglisten pro Woche (Neustart jeden Sonntag 0 Uhr),
--  Reichtums-Rangliste nur mit Platz (ohne Beträge).
-- =====================================================================

-- Beginn der aktuellen Woche: letzter Sonntag 0:00 Uhr deutscher Zeit
create or replace function public.week_start()
returns timestamptz language sql stable set search_path = public as $$
  select (date_trunc('week', (now() at time zone 'Europe/Berlin') + interval '1 day') - interval '1 day') at time zone 'Europe/Berlin'
$$;

create or replace function public.game_board(g text)
returns table (user_id uuid, best integer) language sql stable security definer set search_path = public as $$
  select s.user_id, max(s.score) as best
  from public.game_scores s join public.profiles p on p.id = s.user_id
  where s.game = g and g in ('kanone', 'kanone-m', 'kanone-s', 'rennen', 'regen', 'regen-m', 'regen-s')
    and s.created_at >= public.week_start()
    and (coalesce(p.shadow, false) = false or p.id = auth.uid())
  group by s.user_id
  order by 2 desc
  limit 10
$$;

-- Reichste Piraten: Top 10 und der eigene Platz. Beträge werden nie herausgegeben.
create or replace function public.rich_board()
returns table (user_id uuid, place integer) language sql stable security definer set search_path = public as $$
  with r as (
    select p.id as user_id, rank() over (order by coalesce(w.coins, 50) desc)::integer as place
    from public.profiles p left join public.wallets w on w.user_id = p.id
    where coalesce(p.shadow, false) = false or p.id = auth.uid()
  )
  select user_id, place from r where place <= 10 or user_id = auth.uid()
  order by place
$$;

-- Developer dürfen alles anlegen, ohne es zu kaufen (auch Event-Sachen)
create or replace function public.shop_equip(k text, item text)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if k not in ('titel', 'rahmen', 'banner') then raise exception 'Ungültig'; end if;
  if item is not null and not (
    exists (select 1 from public.owned_items o join public.shop_items i on i.id = o.item_id
            where o.user_id = uid and o.item_id = item and i.kind = k)
    or (public.my_role() = 'dev' and exists (select 1 from public.shop_items i where i.id = item and i.kind = k))
  ) then
    raise exception 'Das gehört dir noch nicht.';
  end if;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  execute format('update public.equipped set %I = $1 where user_id = $2', k) using item, uid;
end $$;

revoke all on function public.week_start(), public.rich_board() from public, anon;
grant execute on function public.week_start(), public.rich_board() to authenticated;
