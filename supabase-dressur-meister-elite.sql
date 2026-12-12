-- =====================================================================
--  Dark Pirates App: Dressur, Reiter "Meister" und "Elite"
--  Legt je 5 leere Figuren (ohne Text, nur Video-Rahmen) an.
-- =====================================================================

insert into public.dressur_figures (pos, section, name, body)
select 2000 + n, 'Meister', '', ''
from generate_series(1, 5) as n
where not exists (select 1 from public.dressur_figures where section = 'Meister');

insert into public.dressur_figures (pos, section, name, body)
select 3000 + n, 'Elite', '', ''
from generate_series(1, 5) as n
where not exists (select 1 from public.dressur_figures where section = 'Elite');

-- Prüfung
select
  (select count(*) from public.dressur_figures where section = 'Beginner') as beginner,
  (select count(*) from public.dressur_figures where section = 'Intermediate') as intermediate,
  (select count(*) from public.dressur_figures where section = 'Meister') as meister,
  (select count(*) from public.dressur_figures where section = 'Elite') as elite;
