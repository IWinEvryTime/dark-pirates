-- =====================================================================
--  Dark Pirates App: Foto-Bingo, Namen beim Ankreuzen
--  Leitung und höher können einschalten, dass man beim Ankreuzen einen
--  Namen eintragen muss. Der Name steht unten im angekreuzten Feld.
-- =====================================================================

alter table public.bingo_cards add column if not exists need_names boolean not null default false;

alter table public.bingo_marks add column if not exists names jsonb not null default '{}'::jsonb;
alter table public.bingo_marks drop constraint if exists bingo_marks_names_check;
alter table public.bingo_marks add constraint bingo_marks_names_check
  check (jsonb_typeof(names) = 'object' and pg_column_size(names) <= 8000);

-- Prüfung
select
  (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'bingo_cards' and column_name = 'need_names') as schalter,
  (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'bingo_marks' and column_name = 'names') as namen;
