-- =====================================================================
--  Dark Pirates App: Ideen-Kasten
--  Jedes eingeloggte Mitglied (auch Probewoche) kann Ideen schicken.
--  Lesen, als gelesen/umgesetzt markieren und löschen: nur Developer.
-- =====================================================================

create table if not exists public.ideas (
  id bigint generated always as identity primary key,
  author uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 3 and 1000),
  status text not null default 'neu' check (status in ('neu', 'gelesen', 'umgesetzt')),
  created_at timestamptz not null default now()
);
create index if not exists ideas_created_idx on public.ideas (created_at desc);

alter table public.ideas enable row level security;

drop policy if exists "Ideen lesen" on public.ideas;
create policy "Ideen lesen" on public.ideas
  for select to authenticated
  using (coalesce(public.my_role() = 'dev', false));

drop policy if exists "Idee schicken" on public.ideas;
create policy "Idee schicken" on public.ideas
  for insert to authenticated
  with check (author = auth.uid() and status = 'neu');

drop policy if exists "Ideen bearbeiten" on public.ideas;
create policy "Ideen bearbeiten" on public.ideas
  for update to authenticated
  using (coalesce(public.my_role() = 'dev', false))
  with check (coalesce(public.my_role() = 'dev', false));

drop policy if exists "Ideen löschen" on public.ideas;
create policy "Ideen löschen" on public.ideas
  for delete to authenticated
  using (coalesce(public.my_role() = 'dev', false));

revoke all on public.ideas from anon;
revoke update on public.ideas from authenticated;
grant select, insert, delete on public.ideas to authenticated;
grant update (status) on public.ideas to authenticated;

-- Schutz vor Spam: höchstens 10 Ideen pro Mitglied und Tag
create or replace function public.ideas_limit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.ideas where author = new.author and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Du hast heute schon 10 Ideen geschickt. Morgen geht es weiter!';
  end if;
  return new;
end $$;
revoke all on function public.ideas_limit() from public, anon;

drop trigger if exists ideas_limit on public.ideas;
create trigger ideas_limit before insert on public.ideas
  for each row execute function public.ideas_limit();

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'ideas') then
    alter publication supabase_realtime add table public.ideas;
  end if;
end $$;
