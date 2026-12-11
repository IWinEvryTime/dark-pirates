-- =====================================================================
--  Dark Pirates App: Live-Aktualisierung ohne Neuladen
--  Meldet Änderungen an Mitgliedern, Pferden, Shop-Sachen, Besitz und
--  Dublonen sofort an die offene App. Die Leserechte (RLS) gelten weiter.
-- =====================================================================
do $$
declare t text;
begin
  foreach t in array array['profiles', 'horses', 'shop_items', 'owned_items', 'wallets', 'announcements'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

select tablename as live_tabellen from pg_publication_tables
where pubname = 'supabase_realtime' and schemaname = 'public' order by 1;
