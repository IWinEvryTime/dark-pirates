-- =====================================================================
--  Dark Pirates App: Rückmeldung zu Ideen
--  Setzt ein Developer eine Idee auf "umgesetzt" oder löscht sie,
--  bekommt die Person, die sie geschickt hat, beim nächsten Einloggen
--  ein Pop-up. Jede Person sieht nur ihre eigenen Rückmeldungen.
-- =====================================================================

create table if not exists public.idea_notices (
  id bigint generated always as identity primary key,
  owner uuid not null,
  idea_id bigint not null,
  kind text not null check (kind in ('umgesetzt', 'abgelehnt')),
  idea_body text not null,
  created_at timestamptz not null default now()
);
create index if not exists idea_notices_owner_idx on public.idea_notices (owner);

alter table public.idea_notices enable row level security;

drop policy if exists "Eigene Rückmeldungen sehen" on public.idea_notices;
create policy "Eigene Rückmeldungen sehen" on public.idea_notices
  for select to authenticated using (owner = auth.uid());

drop policy if exists "Eigene Rückmeldungen wegklicken" on public.idea_notices;
create policy "Eigene Rückmeldungen wegklicken" on public.idea_notices
  for delete to authenticated using (owner = auth.uid());

revoke all on public.idea_notices from anon, authenticated;
grant select, delete on public.idea_notices to authenticated;

-- Automatisch: Rückmeldung anlegen (bzw. zurücknehmen, wenn wieder geöffnet)
create or replace function public.ideas_notify()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    delete from public.idea_notices where idea_id = old.id;
    -- nicht, wenn das ganze Profil gelöscht wird
    insert into public.idea_notices (owner, idea_id, kind, idea_body)
      select old.author, old.id, 'abgelehnt', old.body where exists (select 1 from public.profiles where id = old.author);
    return old;
  end if;
  if new.status = 'umgesetzt' and old.status is distinct from 'umgesetzt' then
    delete from public.idea_notices where idea_id = new.id;
    insert into public.idea_notices (owner, idea_id, kind, idea_body) values (new.author, new.id, 'umgesetzt', new.body);
  elsif old.status = 'umgesetzt' and new.status <> 'umgesetzt' then
    delete from public.idea_notices where idea_id = new.id and kind = 'umgesetzt';
  end if;
  return new;
end $$;
revoke all on function public.ideas_notify() from public, anon, authenticated;

drop trigger if exists ideas_notify_upd on public.ideas;
create trigger ideas_notify_upd after update of status on public.ideas
  for each row execute function public.ideas_notify();

drop trigger if exists ideas_notify_del on public.ideas;
create trigger ideas_notify_del after delete on public.ideas
  for each row execute function public.ideas_notify();

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'idea_notices') then
    alter publication supabase_realtime add table public.idea_notices;
  end if;
end $$;
