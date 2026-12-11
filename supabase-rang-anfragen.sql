-- =====================================================================
--  Dark Pirates App: Developer sehen alles + Rang-Anfragen
--  1. Developer sehen die Dublonen aller Mitglieder und auch unsichtbare Mitglieder.
--  2. Rang anfragen:
--     - Champion bis Probewoche: wird sofort vergeben.
--     - Reitlehrerin: muss von Leitung, Besitzerin oder Developer angenommen werden.
--     - Leitung: muss von Besitzerin oder Developer angenommen werden.
--     - Besitzerin: muss von einem Developer angenommen werden.
--     - Developer kann man nicht anfragen.
-- =====================================================================

-- ---------- 1. Developer sehen alles ----------
drop policy if exists "Eigene Dublonen" on public.wallets;
create policy "Eigene Dublonen" on public.wallets for select to authenticated
  using (user_id = auth.uid() or public.my_role() = 'dev');

drop policy if exists "Crew sehen" on public.profiles;
create policy "Crew sehen" on public.profiles
  for select to authenticated using (not shadow or id = auth.uid() or public.my_role() = 'dev');

-- ---------- 2. Rang-Anfragen ----------
create table if not exists public.rank_requests (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null check (role in ('reitlehrerin', 'offizier', 'kapitaen')),
  status text not null default 'offen' check (status in ('offen', 'angenommen', 'abgelehnt')),
  created_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz
);
create unique index if not exists rank_requests_one_open on public.rank_requests (user_id) where status = 'offen';

-- Wer darf eine Anfrage für Rang r annehmen?
create or replace function public.can_grant(r text)
returns boolean language sql stable security definer set search_path = public as $$
  select case r
    when 'reitlehrerin' then public.my_role() in ('dev', 'kapitaen', 'offizier')
    when 'offizier' then public.my_role() in ('dev', 'kapitaen')
    when 'kapitaen' then public.my_role() = 'dev'
    else false end
$$;

alter table public.rank_requests enable row level security;
drop policy if exists "Rang-Anfragen sehen" on public.rank_requests;
create policy "Rang-Anfragen sehen" on public.rank_requests for select to authenticated
  using (user_id = auth.uid() or public.can_grant(role));
revoke all on public.rank_requests from anon, authenticated;
grant select on public.rank_requests to authenticated;

-- Rang anfragen. Antwort: 'sofort' (schon vergeben) oder 'angefragt' (wartet auf Annahme).
create or replace function public.request_rank(r text)
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); cur text := public.my_role();
begin
  if uid is null or cur = '' then raise exception 'Nicht angemeldet'; end if;
  if r = cur then raise exception 'Diesen Rang hast du schon.'; end if;
  if r in ('champion', 'elite', 'meisterin', 'erfahrene_reiterin', 'schuelerin', 'mitglied', 'anfaenger', 'probewoche') then
    if cur = 'dev' and (select count(*) from public.profiles where role = 'dev') <= 1 then
      raise exception 'LETZTER_DEV';
    end if;
    delete from public.rank_requests where user_id = uid and status = 'offen';
    update public.profiles set role = r, shadow = false where id = uid;
    return 'sofort';
  end if;
  if r not in ('reitlehrerin', 'offizier', 'kapitaen') then raise exception 'Diesen Rang kann man nicht anfragen.'; end if;
  delete from public.rank_requests where user_id = uid and status = 'offen';
  insert into public.rank_requests (user_id, role) values (uid, r);
  return 'angefragt';
end $$;

-- Eigene offene Anfrage zurückziehen
create or replace function public.cancel_rank_request()
returns void language sql security definer set search_path = public as $$
  delete from public.rank_requests where user_id = auth.uid() and status = 'offen'
$$;

-- Anfrage annehmen oder ablehnen
create or replace function public.decide_rank_request(req bigint, ok boolean)
returns void language plpgsql security definer set search_path = public as $$
declare q public.rank_requests; them text;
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
  update public.rank_requests set status = case when ok then 'angenommen' else 'abgelehnt' end,
    decided_by = auth.uid(), decided_at = now() where id = req;
end $$;

revoke all on function public.request_rank(text), public.cancel_rank_request(), public.decide_rank_request(bigint, boolean), public.can_grant(text) from public, anon;
grant execute on function public.request_rank(text), public.cancel_rank_request(), public.decide_rank_request(bigint, boolean), public.can_grant(text) to authenticated;

-- Live-Aktualisierung für Anfragen
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'rank_requests') then
    alter publication supabase_realtime add table public.rank_requests;
  end if;
end $$;

-- Prüfung
select
  (select count(*) from pg_proc where proname in ('request_rank', 'cancel_rank_request', 'decide_rank_request', 'can_grant')) as funktionen,
  (select to_regclass('public.rank_requests') is not null) as tabelle,
  (select count(*) from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'rank_requests') as live;
