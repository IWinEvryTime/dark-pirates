-- =====================================================================
--  Dark Pirates App: Feedback- und Ticketsystem
--  Jedes Mitglied hat pro Bereich einen eigenen Chat:
--    'spiel'   = Fragen zum Spiel und zum Club  -> Reitlehrerin, Leitung, Besitzerin, Developer
--    'technik' = technische Fragen zur App      -> nur Developer
--  Andere Mitglieder sehen fremde Chats nie.
-- =====================================================================

create table if not exists public.tickets (
  id bigint generated always as identity primary key,
  owner uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('spiel', 'technik')),
  status text not null default 'offen' check (status in ('offen', 'erledigt')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_author uuid,
  owner_seen_at timestamptz not null default now(),
  staff_seen_at timestamptz not null default now(),
  unique (owner, kind)
);

create table if not exists public.ticket_messages (
  id bigint generated always as identity primary key,
  ticket_id bigint not null references public.tickets(id) on delete cascade,
  author uuid not null default auth.uid(),
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index if not exists ticket_messages_ticket_idx on public.ticket_messages (ticket_id, created_at);

-- Darf ich Tickets dieses Bereichs bearbeiten?
create or replace function public.ticket_staff(k text)
returns boolean language sql stable security definer set search_path = public as $$
  select case when k = 'technik' then coalesce(public.my_role() = 'dev', false)
              else coalesce(public.my_role() in ('dev', 'kapitaen', 'offizier', 'reitlehrerin'), false) end
$$;

-- Darf ich dieses Ticket sehen (eigenes oder als Bearbeiter)?
create or replace function public.ticket_access(t bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.tickets x
                 where x.id = t and (x.owner = auth.uid() or public.ticket_staff(x.kind)))
$$;

alter table public.tickets enable row level security;
alter table public.ticket_messages enable row level security;

drop policy if exists "Tickets sehen" on public.tickets;
create policy "Tickets sehen" on public.tickets
  for select to authenticated
  using (owner = auth.uid() or public.ticket_staff(kind));

drop policy if exists "Ticket anlegen" on public.tickets;
create policy "Ticket anlegen" on public.tickets
  for insert to authenticated
  with check (owner = auth.uid() and status = 'offen');

drop policy if exists "Ticket-Nachrichten sehen" on public.ticket_messages;
create policy "Ticket-Nachrichten sehen" on public.ticket_messages
  for select to authenticated
  using (public.ticket_access(ticket_id));

drop policy if exists "Ticket-Nachricht schreiben" on public.ticket_messages;
create policy "Ticket-Nachricht schreiben" on public.ticket_messages
  for insert to authenticated
  with check (author = auth.uid() and public.ticket_access(ticket_id));

revoke all on public.tickets, public.ticket_messages from anon;
revoke update, delete on public.tickets, public.ticket_messages from authenticated;
grant select, insert on public.tickets, public.ticket_messages to authenticated;

-- Neue Nachricht: Ticket aktualisieren. Schreibt das Mitglied selbst, wird das Ticket wieder offen.
create or replace function public.ticket_on_message()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.tickets t set
    updated_at = new.created_at,
    last_author = new.author,
    status = case when new.author = t.owner then 'offen' else t.status end,
    owner_seen_at = case when new.author = t.owner then new.created_at else t.owner_seen_at end,
    staff_seen_at = case when new.author <> t.owner then new.created_at else t.staff_seen_at end
  where t.id = new.ticket_id;
  return new;
end $$;

drop trigger if exists ticket_on_message on public.ticket_messages;
create trigger ticket_on_message after insert on public.ticket_messages
  for each row execute function public.ticket_on_message();

-- Bearbeiter: Ticket als erledigt markieren oder wieder öffnen
create or replace function public.ticket_set_status(t bigint, s text)
returns void language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if s not in ('offen', 'erledigt') then raise exception 'Ungültiger Status'; end if;
  select kind into k from public.tickets where id = t;
  if k is null or not public.ticket_staff(k) then raise exception 'Keine Berechtigung'; end if;
  update public.tickets set status = s where id = t;
end $$;

-- Gelesen markieren (für den roten Punkt)
create or replace function public.ticket_seen(t bigint)
returns void language plpgsql security definer set search_path = public as $$
declare o uuid; k text;
begin
  select owner, kind into o, k from public.tickets where id = t;
  if o is null then return; end if;
  if o = auth.uid() then
    update public.tickets set owner_seen_at = now() where id = t;
  elsif public.ticket_staff(k) then
    update public.tickets set staff_seen_at = now() where id = t;
  end if;
end $$;

revoke all on function public.ticket_staff(text), public.ticket_access(bigint),
  public.ticket_set_status(bigint, text), public.ticket_seen(bigint), public.ticket_on_message() from public, anon;
grant execute on function public.ticket_staff(text), public.ticket_access(bigint),
  public.ticket_set_status(bigint, text), public.ticket_seen(bigint) to authenticated;

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'tickets') then
    alter publication supabase_realtime add table public.tickets;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'ticket_messages') then
    alter publication supabase_realtime add table public.ticket_messages;
  end if;
end $$;
