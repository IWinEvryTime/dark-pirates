-- =====================================================================
--  Dark Pirates App: Crew-Chat (öffentlicher Chat für alle Mitglieder)
--  Lesen und schreiben: alle angemeldeten Mitglieder.
--  Löschen: eigene Nachrichten, Leitung und darüber dürfen alle löschen.
--  Höchstens eine Nachricht alle 2 Sekunden pro Person.
-- =====================================================================

create table if not exists public.public_messages (
  id bigint generated always as identity primary key,
  author uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists public_messages_created on public.public_messages (created_at desc);
alter table public.public_messages enable row level security;

drop policy if exists "Crew liest Chat" on public.public_messages;
create policy "Crew liest Chat" on public.public_messages
  for select to authenticated using (public.my_role() <> '');
drop policy if exists "Crew schreibt Chat" on public.public_messages;
create policy "Crew schreibt Chat" on public.public_messages
  for insert to authenticated with check (public.my_role() <> '' and author = auth.uid());
drop policy if exists "Crew-Chat löschen" on public.public_messages;
create policy "Crew-Chat löschen" on public.public_messages
  for delete to authenticated
  using (author = auth.uid() or public.my_role() in ('dev', 'kapitaen', 'offizier'));

revoke all on public.public_messages from anon, authenticated;
grant select, insert, delete on public.public_messages to authenticated;

-- Spam-Bremse
create or replace function public.public_messages_slow()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.public_messages where author = new.author and created_at > now() - interval '2 seconds') then
    raise exception 'Nicht so schnell! Warte kurz.';
  end if;
  new.created_at := now();
  return new;
end $$;
drop trigger if exists public_messages_slow on public.public_messages;
create trigger public_messages_slow before insert on public.public_messages
  for each row execute function public.public_messages_slow();

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'public_messages') then
    alter publication supabase_realtime add table public.public_messages;
  end if;
end $$;

-- Prüfung (neue Mitglieder starten weiter in der Probewoche)
select
  (select to_regclass('public.public_messages') is not null) as chat_tabelle,
  (select count(*) from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'public_messages') as live,
  (select column_default from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'role') as standard_rang,
  (select prosrc like '%r text := ''probewoche''%' from pg_proc where proname = 'handle_new_user') as neue_in_probewoche;
