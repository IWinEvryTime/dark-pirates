-- =====================================================================
--  Dark Pirates App: Eigene Titel sind für Leitung, Besitzerin und Developer kostenlos.
--  Alle anderen zahlen 5.000 Dublonen.
-- =====================================================================
create or replace function public.buy_custom_title(t text)
returns json language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); nm text := regexp_replace(btrim(coalesce(t, '')), '\s+', ' ', 'g'); c integer; nid bigint;
  price integer := case when public.my_role() in ('dev', 'kapitaen', 'offizier') then 0 else 5000 end;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if char_length(nm) < 2 or char_length(nm) > 24 then raise exception 'Der Titel braucht 2 bis 24 Zeichen.'; end if;
  if exists (select 1 from public.custom_titles where user_id = uid and lower(name) = lower(nm)) then
    raise exception 'Diesen Titel hast du schon.';
  end if;
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  select coins into c from public.wallets where user_id = uid for update;
  if c < price then raise exception 'Nicht genug Dublonen.'; end if;
  if price > 0 then
    update public.wallets set coins = coins - price, updated_at = now() where user_id = uid returning coins into c;
  end if;
  insert into public.custom_titles (user_id, name) values (uid, nm) returning id into nid;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  update public.equipped set custom_title = nid, titel = null where user_id = uid;
  return json_build_object('coins', c, 'id', nid, 'name', nm);
end $$;

select count(*) as funktion from pg_proc where proname = 'buy_custom_title';
