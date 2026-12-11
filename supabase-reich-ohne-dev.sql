-- Dark Pirates App: Reichste Piraten ohne Developer
create or replace function public.rich_board()
returns table (user_id uuid, place integer) language sql stable security definer set search_path = public as $$
  with r as (
    select p.id as user_id, rank() over (order by coalesce(w.coins, 50) desc)::integer as place
    from public.profiles p left join public.wallets w on w.user_id = p.id
    where p.role <> 'dev'
      and (coalesce(p.shadow, false) = false or p.id = auth.uid())
  )
  select user_id, place from r where place <= 10 or user_id = auth.uid()
  order by place
$$;
