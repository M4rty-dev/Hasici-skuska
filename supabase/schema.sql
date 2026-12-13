-- =====================================================================
-- Hasičská skúška – účty s menom a PINom (Supabase / PostgreSQL)
-- Spusti celý tento súbor raz v Supabase → SQL Editor → Run.
-- =====================================================================

-- pgcrypto: funkcie crypt() a gen_salt() na bezpečné hashovanie PINu (bcrypt)
create extension if not exists pgcrypto with schema extensions;

-- Tabuľka účtov: meno, hash PINu, prístupový token a pokrok (JSON)
create table if not exists public.ucty (
  id          uuid primary key default gen_random_uuid(),
  meno        text not null unique check (char_length(meno) between 2 and 40),
  pin_hash    text not null,
  token       uuid not null unique default gen_random_uuid(),
  data        jsonb,
  zle_pokusy  int  not null default 0,
  zamknute_do timestamptz,
  vytvorene   timestamptz not null default now(),
  upravene    timestamptz not null default now()
);

-- RLS zapnuté a ŽIADNE pravidlá = k tabuľke sa cez API nedostane nikto.
-- Appka môže volať len funkcie nižšie.
alter table public.ucty enable row level security;
revoke all on public.ucty from anon, authenticated;

-- ---------------------------------------------------------------------
-- Registrácia: vytvorí účet a vráti token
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
  if exists (select 1 from ucty where meno = m) then
    raise exception 'Toto meno je už obsadené, zvoľ iné';
  end if;
  insert into ucty (meno, pin_hash)
  values (m, crypt(p_pin, gen_salt('bf')))
  returning token into t;
  return json_build_object('token', t, 'meno', m);
end;
$$;

-- ---------------------------------------------------------------------
-- Prihlásenie: overí PIN, po 5 zlých pokusoch zamkne účet na 15 minút.
-- Pri chybe vracia {"error": ...} (nie výnimku), aby sa počítadlo
-- zlých pokusov uložilo – výnimka by zmenu vrátila späť.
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
begin
  select * into r from ucty where meno = m;
  if not found then
    return json_build_object('error', 'Nesprávne meno alebo PIN');
  end if;
  if r.zamknute_do is not null and r.zamknute_do > now() then
    return json_build_object('error', 'Príliš veľa zlých pokusov. Skús to znova o 15 minút.');
  end if;
  if r.pin_hash = crypt(coalesce(p_pin, ''), r.pin_hash) then
    update ucty set zle_pokusy = 0, zamknute_do = null where id = r.id;
    return json_build_object('token', r.token, 'meno', r.meno, 'data', r.data, 'upravene', r.upravene);
  end if;
  update ucty
     set zle_pokusy  = r.zle_pokusy + 1,
         zamknute_do = case when r.zle_pokusy + 1 >= 5 then now() + interval '15 minutes' else null end
   where id = r.id;
  return json_build_object('error', 'Nesprávne meno alebo PIN');
end;
$$;

-- ---------------------------------------------------------------------
-- Načítanie pokroku podľa tokenu
-- ---------------------------------------------------------------------
create or replace function public.nacitaj(p_token uuid)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  r ucty%rowtype;
begin
  select * into r from ucty where token = p_token;
  if not found then
    raise exception 'Neplatné prihlásenie, prihlás sa znova';
  end if;
  return json_build_object('meno', r.meno, 'data', r.data, 'upravene', r.upravene);
end;
$$;

-- ---------------------------------------------------------------------
-- Uloženie pokroku podľa tokenu (max. ~1 MB)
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
  if pg_column_size(p_data) > 1000000 then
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

-- Funkcie smie volať appka (rola anon); nikto iný ich nepotrebuje
revoke all on function public.registracia(text, text) from public;
revoke all on function public.prihlasenie(text, text) from public;
revoke all on function public.nacitaj(uuid)           from public;
revoke all on function public.uloz(uuid, jsonb)       from public;
grant execute on function public.registracia(text, text) to anon, authenticated;
grant execute on function public.prihlasenie(text, text) to anon, authenticated;
grant execute on function public.nacitaj(uuid)           to anon, authenticated;
grant execute on function public.uloz(uuid, jsonb)       to anon, authenticated;
