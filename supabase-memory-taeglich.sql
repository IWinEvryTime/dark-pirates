-- =====================================================================
--  Dark Pirates App: Memory nur einmal am Tag, dafür sofort 120 Dublonen.
--  (Wer heute schon Memory gespielt hat, bekommt beim nächsten Mal den Rest bis 120.)
-- =====================================================================

create or replace function public.game_finish(g text, s integer)
returns json language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  base text := split_part(g, '-', 1);
  sc integer; rw integer; today_sum integer; last_at timestamptz; min_gap interval; cap constant int := 120;
  coins_now integer; dstart timestamptz;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if not exists (select 1 from public.profiles where id = uid) then raise exception 'Kein Profil'; end if;
  case g
    when 'kanone'   then sc := least(greatest(s, 0), 60);   rw := least(sc, 35);              min_gap := interval '25 seconds';
    when 'kanone-m' then sc := least(greatest(s, 0), 60);   rw := least(sc * 3 / 2, 40);      min_gap := interval '25 seconds';
    when 'kanone-s' then sc := least(greatest(s, 0), 60);   rw := least(sc * 2, 45);          min_gap := interval '25 seconds';
    when 'rennen'   then sc := least(greatest(s, 0), 4000); rw := least(sc / 40, 40);         min_gap := interval '4 seconds';
    when 'regen'    then sc := least(greatest(s, 0), 500);  rw := least(sc / 8, 40);          min_gap := interval '10 seconds';
    when 'regen-m'  then sc := least(greatest(s, 0), 500);  rw := least(sc / 7, 45);          min_gap := interval '10 seconds';
    when 'regen-s'  then sc := least(greatest(s, 0), 500);  rw := least(sc / 6, 50);          min_gap := interval '10 seconds';
    when 'schatz'   then sc := least(greatest(s, 12), 120); rw := cap;                        min_gap := interval '15 seconds';
    when 'quiz'     then sc := least(greatest(s, 0), 8);    rw := sc * 3;                     min_gap := interval '15 seconds';
    else raise exception 'Unbekanntes Spiel';
  end case;
  select max(created_at) into last_at from public.game_scores where user_id = uid and split_part(game, '-', 1) = base;
  if last_at is not null and last_at > now() - min_gap then
    raise exception 'Nicht so schnell, Pirat! Warte kurz.';
  end if;
  dstart := (date_trunc('day', now() at time zone 'Europe/Berlin')) at time zone 'Europe/Berlin';
  select coalesce(sum(reward), 0) into today_sum from public.game_scores
    where user_id = uid and split_part(game, '-', 1) = base and created_at >= dstart;
  if base = 'schatz' and today_sum >= cap then
    raise exception 'Memory kannst du nur einmal am Tag spielen. Morgen wieder!';
  end if;
  rw := greatest(0, least(rw, cap - today_sum));
  insert into public.game_scores (user_id, game, score, reward) values (uid, g, sc, rw);
  insert into public.wallets (user_id, coins) values (uid, 50) on conflict (user_id) do nothing;
  update public.wallets set coins = coins + rw, updated_at = now() where user_id = uid returning coins into coins_now;
  return json_build_object('reward', rw, 'coins', coins_now, 'score', sc, 'today', today_sum + rw, 'cap', cap);
end $$;

select count(*) as funktion from pg_proc where proname = 'game_finish';
