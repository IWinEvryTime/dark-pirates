-- =====================================================================
--  Dark Pirates App: eigenen Namen ändern
--  Angemeldet wird sich mit Gamertag + Nachname. Daraus wird die interne
--  Login-Adresse berechnet (wie loginMail in der App). Deshalb werden Name
--  und Login-Adresse immer zusammen geändert. Das Passwort bleibt gleich.
-- =====================================================================

create or replace function public.login_mail(f text, l text)
returns text language sql stable set search_path = public as $$
  select substr(encode(sha256(convert_to(
    lower(btrim(regexp_replace(f, '\s+', ' ', 'g'))) || '|' || lower(btrim(regexp_replace(l, '\s+', ' ', 'g'))), 'UTF8')), 'hex'), 1, 32)
    || '@darkpirates.app'
$$;
revoke all on function public.login_mail(text, text) from public, anon, authenticated;

-- mail = von der App berechnete Adresse. Stimmt sie nicht mit unserer überein,
-- wird nichts geändert, sonst könnte sich die Person nicht mehr anmelden.
create or replace function public.rename_me(f text, l text, mail text)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  nf text := btrim(regexp_replace(coalesce(f, ''), '\s+', ' ', 'g'));
  nl text := btrim(regexp_replace(coalesce(l, ''), '\s+', ' ', 'g'));
  m text := public.login_mail(nf, nl);
begin
  if uid is null or coalesce(public.my_role(), '') = '' then raise exception 'KEINE_RECHTE'; end if;
  if nf = '' or nl = '' then raise exception 'NAME_FEHLT'; end if;
  if char_length(nf) > 30 or char_length(nl) > 30 then raise exception 'NAME_ZU_LANG'; end if;
  if m is distinct from mail then raise exception 'NAME_ZEICHEN'; end if;
  if exists (select 1 from public.profiles where id <> uid and lower(first) = lower(nf) and lower(last) = lower(nl))
     or exists (select 1 from auth.users where id <> uid and email = m) then
    raise exception 'NAME_VERGEBEN';
  end if;

  update public.profiles set first = nf, last = nl where id = uid;
  update auth.users set email = m, updated_at = now(),
    raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb) || jsonb_build_object('first', nf, 'last', nl)
    where id = uid;
  if not found then raise exception 'KEINE_RECHTE'; end if;
  update auth.identities set identity_data = identity_data || jsonb_build_object('email', m), updated_at = now()
    where user_id = uid and provider = 'email';
  update public.bingo_wins set name = nf || ' ' || nl where user_id = uid;
exception when unique_violation then
  raise exception 'NAME_VERGEBEN';
end $$;
revoke all on function public.rename_me(text, text, text) from public, anon;
grant execute on function public.rename_me(text, text, text) to authenticated;

-- Prüfung: passt unsere Berechnung zu den vorhandenen Konten? (nur Anzahlen)
select
  count(*) as konten,
  count(*) filter (where u.email = public.login_mail(p.first, p.last)) as passend,
  has_table_privilege('postgres', 'auth.users', 'update') as darf_users,
  has_table_privilege('postgres', 'auth.identities', 'update') as darf_identities,
  has_function_privilege('anon', 'public.rename_me(text,text,text)', 'execute') as ohne_login
from public.profiles p join auth.users u on u.id = p.id;
