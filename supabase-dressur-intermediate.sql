-- =====================================================================
--  Dark Pirates App: Dressur, Reiter "Intermediate"
--  Legt 5 leere Figuren (ohne Text, nur Video-Rahmen) an.
--  Videopfade dürfen jetzt mehrere Teile haben (für Videos bis 100 MB).
-- =====================================================================

alter table public.dressur_figures drop constraint if exists dressur_figures_video_path_check;
alter table public.dressur_figures add constraint dressur_figures_video_path_check
  check (video_path is null or char_length(video_path) <= 600);

insert into public.dressur_figures (pos, section, name, body)
select 1000 + n, 'Intermediate', '', ''
from generate_series(1, 5) as n
where not exists (select 1 from public.dressur_figures where section = 'Intermediate');

-- Prüfung
select
  (select count(*) from public.dressur_figures where section = 'Beginner') as beginner,
  (select count(*) from public.dressur_figures where section = 'Intermediate') as intermediate,
  (select file_size_limit from storage.buckets where id = 'dressur') as max_pro_teil;
