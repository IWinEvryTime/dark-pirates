-- =====================================================================
--  Dark Pirates App:
--  1. Eigene Titel für 5.000 Dublonen (beliebig viele, bleiben gespeichert)
--  2. Rang-Anfragen: Jeder Rang muss angenommen werden, nur von Leitung und darüber.
--     Leitung: Besitzerin oder Developer. Besitzerin: nur Developer.
--     Wer angefragt hat, bekommt eine Nachricht, wer angenommen hat.
--  3. Memory mit 12 Paaren (Belohnung angepasst)
-- =====================================================================

-- ---------- 1. Eigene Titel ----------
create table if not exists public.custom_titles (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  name text not null check (char_length(name) between 2 and 24),
  created_at timestamptz not null default now()
);
alter table public.custom_titles enable row level security;
drop policy if exists "Eigene Titel sehen" on public.custom_titles;
create policy "Eigene Titel sehen" on public.custom_titles for select to authenticated using (true);
revoke all on public.custom_titles from anon, authenticated;
grant select on public.custom_titles to authenticated;

alter table public.equipped add column if not exists custom_title bigint references public.custom_titles(id) on delete set null;

create or replace function public.buy_custom_title(t text)
returns json language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); nm text := regexp_replace(btrim(coalesce(t, '')), '\s+', ' ', 'g'); c integer; nid bigint;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if char_length(nm) < 2 or char_length(nm) > 24 then raise exception 'Der Titel braucht 2 bis 24 Zeichen.'; end if;
  if exists (select 1 from public.custom_titles where user_id = uid and lower(name) = lower(nm)) then
    raise exception 'Diesen Titel hast du schon.';
  end if;
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  select coins into c from public.wallets where user_id = uid for update;
  if c < 5000 then raise exception 'Nicht genug Dublonen.'; end if;
  update public.wallets set coins = coins - 5000, updated_at = now() where user_id = uid returning coins into c;
  insert into public.custom_titles (user_id, name) values (uid, nm) returning id into nid;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  update public.equipped set custom_title = nid, titel = null where user_id = uid;
  return json_build_object('coins', c, 'id', nid, 'name', nm);
end $$;

create or replace function public.equip_custom_title(cid bigint)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if cid is not null and not exists (select 1 from public.custom_titles where id = cid and user_id = uid) then
    raise exception 'Das gehört dir noch nicht.';
  end if;
  insert into public.equipped (user_id) values (uid) on conflict (user_id) do nothing;
  if cid is null then update public.equipped set custom_title = null where user_id = uid;
  else update public.equipped set custom_title = cid, titel = null where user_id = uid; end if;
end $$;

-- Leitung und darüber können unpassende eigene Titel löschen
create or replace function public.delete_custom_title(cid bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.my_role() not in ('dev', 'kapitaen', 'offizier') then raise exception 'KEINE_RECHTE'; end if;
  delete from public.custom_titles where id = cid;
end $$;

-- Shop-Titel anlegen nimmt den eigenen Titel ab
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
  if k = 'titel' and item is not null then update public.equipped set custom_title = null where user_id = uid; end if;
end $$;

revoke all on function public.buy_custom_title(text), public.equip_custom_title(bigint), public.delete_custom_title(bigint) from public, anon;
grant execute on function public.buy_custom_title(text), public.equip_custom_title(bigint), public.delete_custom_title(bigint) to authenticated;

-- ---------- 2. Rang-Anfragen: alles muss angenommen werden ----------
alter table public.rank_requests drop constraint if exists rank_requests_role_check;
alter table public.rank_requests add constraint rank_requests_role_check check (role in (
  'kapitaen', 'offizier', 'reitlehrerin', 'champion', 'elite', 'meisterin', 'erfahrene_reiterin',
  'schuelerin', 'mitglied', 'anfaenger', 'probewoche'));
alter table public.rank_requests add column if not exists decided_name text;
alter table public.rank_requests add column if not exists seen boolean not null default false;
update public.rank_requests set seen = true where status <> 'offen' and decided_name is null;

create or replace function public.can_grant(r text)
returns boolean language sql stable security definer set search_path = public as $$
  select case
    when r = 'kapitaen' then public.my_role() = 'dev'
    when r = 'offizier' then public.my_role() in ('dev', 'kapitaen')
    when r in ('reitlehrerin', 'champion', 'elite', 'meisterin', 'erfahrene_reiterin',
               'schuelerin', 'mitglied', 'anfaenger', 'probewoche') then public.my_role() in ('dev', 'kapitaen', 'offizier')
    else false end
$$;

create or replace function public.request_rank(r text)
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); cur text := public.my_role();
begin
  if uid is null or cur = '' then raise exception 'Nicht angemeldet'; end if;
  if r = cur then raise exception 'Diesen Rang hast du schon.'; end if;
  if r is null or r not in ('kapitaen', 'offizier', 'reitlehrerin', 'champion', 'elite', 'meisterin',
                            'erfahrene_reiterin', 'schuelerin', 'mitglied', 'anfaenger', 'probewoche') then
    raise exception 'Diesen Rang kann man nicht anfragen.';
  end if;
  delete from public.rank_requests where user_id = uid and status = 'offen';
  insert into public.rank_requests (user_id, role) values (uid, r);
  return 'angefragt';
end $$;

create or replace function public.decide_rank_request(req bigint, ok boolean)
returns void language plpgsql security definer set search_path = public as $$
declare q public.rank_requests; them text; who text;
begin
  select * into q from public.rank_requests where id = req and status = 'offen' for update;
  if not found then raise exception 'Diese Anfrage gibt es nicht mehr.'; end if;
  if q.user_id = auth.uid() then raise exception 'Deine eigene Anfrage kann jemand anderes annehmen.'; end if;
  if not public.can_grant(q.role) then raise exception 'KEINE_RECHTE'; end if;
  if ok then
    select role into them from public.profiles where id = q.user_id;
    if them = 'dev' and (select count(*) from public.profiles where role = 'dev') <= 1 then
      raise exception 'LETZTER_DEV';
    end if;
    update public.profiles set role = q.role, shadow = false where id = q.user_id;
  end if;
  select first || ' ' || last into who from public.profiles where id = auth.uid();
  update public.rank_requests set status = case when ok then 'angenommen' else 'abgelehnt' end,
    decided_by = auth.uid(), decided_at = now(), decided_name = who, seen = false where id = req;
end $$;

create or replace function public.rank_seen(req bigint)
returns void language sql security definer set search_path = public as $$
  update public.rank_requests set seen = true where id = req and user_id = auth.uid()
$$;
revoke all on function public.rank_seen(bigint) from public, anon;
grant execute on function public.rank_seen(bigint) to authenticated;

-- ---------- 3. Memory mit 12 Paaren ----------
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
    when 'kanone-m' then sc := least(greatest(s, 0), 60);   rw := least(sc * 3 / 2, 40);      min_gap := interval '25 seconds';
    when 'kanone-s' then sc := least(greatest(s, 0), 60);   rw := least(sc * 2, 45);          min_gap := interval '25 seconds';
    when 'rennen'   then sc := least(greatest(s, 0), 4000); rw := least(sc / 40, 40);         min_gap := interval '4 seconds';
    when 'regen'    then sc := least(greatest(s, 0), 500);  rw := least(sc / 8, 40);          min_gap := interval '10 seconds';
    when 'regen-m'  then sc := least(greatest(s, 0), 500);  rw := least(sc / 7, 45);          min_gap := interval '10 seconds';
    when 'regen-s'  then sc := least(greatest(s, 0), 500);  rw := least(sc / 6, 50);          min_gap := interval '10 seconds';
    when 'schatz'   then sc := least(greatest(s, 12), 120); rw := greatest(10, 34 - (sc - 12) * 3 / 2); min_gap := interval '15 seconds';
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

-- Live-Aktualisierung für eigene Titel
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'custom_titles') then
    alter publication supabase_realtime add table public.custom_titles;
  end if;
end $$;

-- Prüfung
select
  (select to_regclass('public.custom_titles') is not null) as titel_tabelle,
  (select count(*) from information_schema.columns where table_name = 'equipped' and column_name = 'custom_title') as titel_spalte,
  (select count(*) from pg_proc where proname in ('buy_custom_title', 'equip_custom_title', 'delete_custom_title', 'rank_seen')) as neue_funktionen,
  (select count(*) from information_schema.columns where table_name = 'rank_requests' and column_name in ('decided_name', 'seen')) as anfrage_spalten;
