-- =====================================================================
--  Dark Pirates App: Wer hat die App installiert?
--  Wird gemerkt, sobald jemand die installierte App öffnet und angemeldet
--  ist. Gespeichert werden nur Mitglied, Geräteart und Zeitpunkt.
--  Lesen dürfen es nur Developer.
-- =====================================================================

create table if not exists public.app_installs (
  user_id uuid not null references public.profiles(id) on delete cascade,
  platform text not null check (platform in ('android', 'ios', 'pc')),
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  primary key (user_id, platform)
);
alter table public.app_installs enable row level security;

drop policy if exists "Developer sehen App-Nutzung" on public.app_installs;
create policy "Developer sehen App-Nutzung" on public.app_installs
  for select to authenticated using (public.my_role() = 'dev');

revoke all on public.app_installs from anon, authenticated;
grant select on public.app_installs to authenticated;

-- Jede Person kann nur sich selbst eintragen
create or replace function public.app_seen(p text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(public.my_role(), '') = '' then raise exception 'Nur für Crew-Mitglieder.'; end if;
  insert into public.app_installs (user_id, platform) values (auth.uid(), p)
  on conflict (user_id, platform) do update set last_at = now();
end $$;
revoke all on function public.app_seen(text) from public, anon;
grant execute on function public.app_seen(text) to authenticated;

-- Prüfung
select
  (select count(*) from pg_policies where schemaname = 'public' and tablename = 'app_installs') as regeln,
  (select relrowsecurity from pg_class where oid = 'public.app_installs'::regclass) as schutz_an,
  has_table_privilege('authenticated', 'public.app_installs', 'insert') as direkt_schreiben,
  has_function_privilege('anon', 'public.app_seen(text)', 'execute') as ohne_login;
