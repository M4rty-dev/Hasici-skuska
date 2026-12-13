-- =====================================================================
-- Hasičská skúška – bezpečnostné vylepšenia (verzia 2.0)
-- Spusti celý tento súbor raz v Supabase → SQL Editor → Run.
-- Predpokladá, že už bežal schema.sql aj admin.sql. Dá sa spustiť opakovane.
-- =====================================================================

-- Indexy na rýchle počítanie nových záznamov (ochrana proti zaplneniu)
create index if not exists ucty_vytvorene_idx       on public.ucty (vytvorene);
create index if not exists zariadenia_vytvorene_idx on public.zariadenia (vytvorene);
create index if not exists zariadenia_upravene_idx  on public.zariadenia (upravene);

-- ---------------------------------------------------------------------
-- Limity na jednom mieste. Bežné používanie sa k nim ani nepriblíži:
--   pokrok jedného človeka má zvyčajne 20 – 150 kB.
-- ---------------------------------------------------------------------
create or replace function public.limit_cfg(k text)
returns bigint
language sql
immutable
as $$
  select case k
    when 'max_data'      then 300000      -- max. veľkosť pokroku jedného záznamu (bajty)
    when 'reg_hodina'    then 40          -- nové účty za hodinu (celkovo)
    when 'reg_den'       then 150         -- nové účty za 24 hodín
    when 'dev_hodina'    then 80          -- nové zariadenia bez účtu za hodinu
    when 'dev_den'       then 300         -- nové zariadenia za 24 hodín
    when 'max_db'        then 350000000   -- nad 350 MB sa nové záznamy nevytvárajú
  end;
$$;

-- Veľkosť oboch tabuliek spolu (aj s indexmi)
create or replace function public.velkost_db()
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select pg_total_relation_size('public.ucty') + pg_total_relation_size('public.zariadenia');
$$;

-- ---------------------------------------------------------------------
-- Registrácia: pribudli limity počtu nových účtov a veľkosti databázy
-- ---------------------------------------------------------------------
create or replace function public.registracia(p_meno text, p_pin text)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  m text := lower(trim(p_meno));
  t uuid;
begin
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    raise exception 'PIN musí mať presne 4 číslice';
  end if;
  if char_length(m) < 2 or char_length(m) > 40 then
    raise exception 'Meno musí mať 2 až 40 znakov';
  end if;
  if (select count(*) from ucty where vytvorene > now() - interval '1 hour') >= limit_cfg('reg_hodina')
     or (select count(*) from ucty where vytvorene > now() - interval '24 hours') >= limit_cfg('reg_den')
     or velkost_db() > limit_cfg('max_db') then
    raise exception 'Registrácia je teraz dočasne obmedzená, skús to o chvíľu';
  end if;
  if exists (select 1 from ucty where meno = m) then
    raise exception 'Toto meno je už obsadené, zvoľ iné';
  end if;
  insert into ucty (meno, pin_hash)
  values (m, crypt(p_pin, gen_salt('bf')))
  returning token into t;
  return json_build_object('token', t, 'meno', m, 'admin', false);
end;
$$;

-- ---------------------------------------------------------------------
-- Prihlásenie: bežný účet sa po 5 zlých PINoch zamkne na 15 min.
-- Admin sa zamyká postupne dlhšie: 15 min, 30 min, 1 h, 2 h … max. 24 h.
-- ---------------------------------------------------------------------
create or replace function public.prihlasenie(p_meno text, p_pin text)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  m text := lower(trim(p_meno));
  r ucty%rowtype;
  n int;
begin
  select * into r from ucty where meno = m;
  if not found then
    return json_build_object('error', 'Nesprávne meno alebo PIN');
  end if;
  if r.zamknute_do is not null and r.zamknute_do > now() then
    return json_build_object('error', 'Príliš veľa zlých pokusov. Účet je dočasne zamknutý.');
  end if;
  if r.pin_hash = crypt(coalesce(p_pin, ''), r.pin_hash) then
    update ucty set zle_pokusy = 0, zamknute_do = null where id = r.id;
    return json_build_object('token', r.token, 'meno', r.meno, 'data', r.data,
                             'upravene', r.upravene, 'admin', r.admin);
  end if;
  n := r.zle_pokusy + 1;
  update ucty
     set zle_pokusy  = n,
         zamknute_do = case
           when n < 5 then null
           when r.admin then now() + least(interval '15 minutes' * power(2, least(n - 5, 7)), interval '24 hours')
           else now() + interval '15 minutes'
         end
   where id = r.id;
  return json_build_object('error', 'Nesprávne meno alebo PIN');
end;
$$;

-- ---------------------------------------------------------------------
-- Uloženie pokroku účtu: nižší limit veľkosti (300 kB)
-- ---------------------------------------------------------------------
create or replace function public.uloz(p_token uuid, p_data jsonb)
returns timestamptz
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  ts timestamptz;
begin
  if pg_column_size(p_data) > limit_cfg('max_data') then
    raise exception 'Údaje sú príliš veľké';
  end if;
  update ucty set data = p_data, upravene = now()
   where token = p_token
  returning upravene into ts;
  if ts is null then
    raise exception 'Neplatné prihlásenie, prihlás sa znova';
  end if;
  return ts;
end;
$$;

-- ---------------------------------------------------------------------
-- Uloženie zariadenia bez účtu: existujúce zariadenie sa uloží vždy,
-- nové len v rámci limitov. Zariadenia neaktívne 120 dní sa zmažú.
-- ---------------------------------------------------------------------
create or replace function public.uloz_zariadenie(p_id uuid, p_popis text, p_data jsonb)
returns timestamptz
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  ts timestamptz;
begin
  if p_id is null then
    raise exception 'Chýba ID zariadenia';
  end if;
  if pg_column_size(p_data) > limit_cfg('max_data') then
    raise exception 'Údaje sú príliš veľké';
  end if;
  update zariadenia set popis = left(p_popis, 60), data = p_data, upravene = now()
   where id = p_id
  returning upravene into ts;
  if ts is not null then
    return ts;
  end if;
  -- nové zariadenie
  delete from zariadenia where upravene < now() - interval '120 days';
  if (select count(*) from zariadenia where vytvorene > now() - interval '1 hour') >= limit_cfg('dev_hodina')
     or (select count(*) from zariadenia where vytvorene > now() - interval '24 hours') >= limit_cfg('dev_den')
     or velkost_db() > limit_cfg('max_db') then
    raise exception 'Ukladanie je teraz dočasne obmedzené';
  end if;
  insert into zariadenia (id, popis, data)
  values (p_id, left(p_popis, 60), p_data)
  on conflict (id) do update set popis = excluded.popis, data = excluded.data, upravene = now()
  returning upravene into ts;
  return ts;
end;
$$;

-- ---------------------------------------------------------------------
-- Zmena PINu používateľom: overí starý PIN, nastaví nový a vydá nový
-- token – ostatné zariadenia sa odhlásia. Zlé staré PINy sa počítajú
-- do rovnakého zámku ako pri prihlásení.
-- ---------------------------------------------------------------------
create or replace function public.zmen_pin(p_token uuid, p_stary text, p_novy text)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  r ucty%rowtype;
  t uuid;
begin
  select * into r from ucty where token = p_token;
  if not found then
    return json_build_object('error', 'Neplatné prihlásenie, prihlás sa znova');
  end if;
  if r.zamknute_do is not null and r.zamknute_do > now() then
    return json_build_object('error', 'Príliš veľa zlých pokusov. Skús to neskôr.');
  end if;
  if p_novy is null or p_novy !~ '^[0-9]{4}$' then
    return json_build_object('error', 'Nový PIN musí mať presne 4 číslice');
  end if;
  if r.pin_hash <> crypt(coalesce(p_stary, ''), r.pin_hash) then
    update ucty
       set zle_pokusy  = r.zle_pokusy + 1,
           zamknute_do = case when r.zle_pokusy + 1 >= 5 then now() + interval '15 minutes' else null end
     where id = r.id;
    return json_build_object('error', 'Súčasný PIN nie je správny');
  end if;
  t := gen_random_uuid();
  update ucty set pin_hash = crypt(p_novy, gen_salt('bf')), token = t, zle_pokusy = 0, zamknute_do = null
   where id = r.id;
  return json_build_object('token', t);
end;
$$;

-- Odhlásenie zo všetkých ostatných zariadení: vydá nový token
create or replace function public.odhlas_vsade(p_token uuid)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  t uuid := gen_random_uuid();
begin
  update ucty set token = t where token = p_token;
  if not found then
    raise exception 'Neplatné prihlásenie, prihlás sa znova';
  end if;
  return json_build_object('token', t);
end;
$$;

-- ---------------------------------------------------------------------
-- Admin nastaví nový PIN: odomkne účet a odhlási používateľa všade
-- ---------------------------------------------------------------------
create or replace function public.admin_pin(p_token uuid, p_id uuid, p_pin text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not je_admin(p_token) then
    raise exception 'Nemáš oprávnenie administrátora';
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    raise exception 'PIN musí mať presne 4 číslice';
  end if;
  update ucty set pin_hash = crypt(p_pin, gen_salt('bf')), token = gen_random_uuid(),
                  zle_pokusy = 0, zamknute_do = null
   where id = p_id and token <> p_token;
  if not found then
    raise exception 'Účet neexistuje alebo je to tvoj vlastný (ten si zmeň v časti Môj účet)';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- Oprávnenia
-- ---------------------------------------------------------------------
revoke all on function public.limit_cfg(text)                 from public, anon, authenticated;
revoke all on function public.velkost_db()                    from public, anon, authenticated;
revoke all on function public.zmen_pin(uuid, text, text)      from public;
revoke all on function public.odhlas_vsade(uuid)              from public;
grant execute on function public.zmen_pin(uuid, text, text)   to anon, authenticated;
grant execute on function public.odhlas_vsade(uuid)           to anon, authenticated;
grant execute on function public.registracia(text, text)      to anon, authenticated;
grant execute on function public.prihlasenie(text, text)      to anon, authenticated;
grant execute on function public.uloz(uuid, jsonb)            to anon, authenticated;
grant execute on function public.uloz_zariadenie(uuid, text, jsonb) to anon, authenticated;
grant execute on function public.admin_pin(uuid, uuid, text)  to anon, authenticated;
