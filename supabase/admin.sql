-- =====================================================================
-- Hasičská skúška – admin panel a ukladanie bez účtu (verzia 1.9)
-- Spusti celý tento súbor raz v Supabase → SQL Editor → Run.
-- Dá sa spustiť aj opakovane, nič existujúce nezmaže.
-- =====================================================================

-- 1) Účty dostanú príznak admin (predvolene false = bežný používateľ)
alter table public.ucty add column if not exists admin boolean not null default false;

-- 2) Pokrok zo zariadení bez účtu. id = náhodné UUID, ktoré si vygeneruje
--    prehliadač a uloží v sebe. Slúži zároveň ako tajný kľúč zariadenia.
create table if not exists public.zariadenia (
  id        uuid primary key,
  popis     text,
  data      jsonb,
  vytvorene timestamptz not null default now(),
  upravene  timestamptz not null default now()
);
alter table public.zariadenia enable row level security;
revoke all on public.zariadenia from anon, authenticated;

-- ---------------------------------------------------------------------
-- Prihlásenie (nová verzia): vracia aj príznak admin.
-- Admin účet sa po 5 zlých PINoch zamkne na 24 hodín (bežný na 15 min),
-- lebo 4-miestny PIN sa inak dá časom uhádnuť.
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
    return json_build_object('error', 'Príliš veľa zlých pokusov. Účet je dočasne zamknutý.');
  end if;
  if r.pin_hash = crypt(coalesce(p_pin, ''), r.pin_hash) then
    update ucty set zle_pokusy = 0, zamknute_do = null where id = r.id;
    return json_build_object('token', r.token, 'meno', r.meno, 'data', r.data,
                             'upravene', r.upravene, 'admin', r.admin);
  end if;
  update ucty
     set zle_pokusy  = r.zle_pokusy + 1,
         zamknute_do = case when r.zle_pokusy + 1 >= 5
                            then now() + case when r.admin then interval '24 hours'
                                              else interval '15 minutes' end
                            else null end
   where id = r.id;
  return json_build_object('error', 'Nesprávne meno alebo PIN');
end;
$$;

-- Načítanie (nová verzia): vracia aj príznak admin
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
  return json_build_object('meno', r.meno, 'data', r.data, 'upravene', r.upravene, 'admin', r.admin);
end;
$$;

-- ---------------------------------------------------------------------
-- Uloženie pokroku zariadenia bez účtu (vytvorí alebo prepíše riadok)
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
  if pg_column_size(p_data) > 1000000 then
    raise exception 'Údaje sú príliš veľké';
  end if;
  insert into zariadenia (id, popis, data)
  values (p_id, left(p_popis, 60), p_data)
  on conflict (id) do update
     set popis = excluded.popis, data = excluded.data, upravene = now()
  returning upravene into ts;
  return ts;
end;
$$;

-- Po prihlásení sa pokrok presunie do účtu, riadok zariadenia sa zmaže
create or replace function public.zmaz_zariadenie(p_id uuid)
returns void
language sql
security definer
set search_path = public, extensions
as $$
  delete from zariadenia where id = p_id;
$$;

-- ---------------------------------------------------------------------
-- Pomocná kontrola: patrí token admin účtu? (appka ju volať nesmie)
-- ---------------------------------------------------------------------
create or replace function public.je_admin(p_token uuid)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select exists (select 1 from ucty where token = p_token and admin);
$$;

-- ---------------------------------------------------------------------
-- Admin: prehľad všetkých účtov a zariadení.
-- Nevracia PIN ani tokeny. Z testov vynechá zoznam odpovedí (items),
-- aby prehľad bol malý.
-- ---------------------------------------------------------------------
create or replace function public.admin_prehlad(p_token uuid)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  res json;
begin
  if not je_admin(p_token) then
    raise exception 'Nemáš oprávnenie administrátora';
  end if;
  select coalesce(json_agg(x order by x.upravene desc), '[]'::json) into res from (
    select 'ucet'::text as typ, u.id, u.meno, u.admin, u.vytvorene, u.upravene,
           (u.zamknute_do is not null and u.zamknute_do > now()) as zamknute,
           jsonb_build_object(
             'st',   u.data->'st',
             'tp',   u.data->'tp',
             'days', u.data->'days',
             'ex',   (select coalesce(jsonb_agg(e - 'items'), '[]'::jsonb)
                        from jsonb_array_elements(
                          case when jsonb_typeof(u.data->'ex') = 'array' then u.data->'ex' else '[]'::jsonb end) e)
           ) as d
      from ucty u
    union all
    select 'zariadenie', z.id, z.popis, false, z.vytvorene, z.upravene, false,
           jsonb_build_object(
             'st',   z.data->'st',
             'tp',   z.data->'tp',
             'days', z.data->'days',
             'ex',   (select coalesce(jsonb_agg(e - 'items'), '[]'::jsonb)
                        from jsonb_array_elements(
                          case when jsonb_typeof(z.data->'ex') = 'array' then z.data->'ex' else '[]'::jsonb end) e)
           )
      from zariadenia z
  ) x;
  return res;
end;
$$;

-- Admin: nastaví používateľovi nový PIN a odomkne účet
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
  update ucty set pin_hash = crypt(p_pin, gen_salt('bf')), zle_pokusy = 0, zamknute_do = null
   where id = p_id;
  if not found then
    raise exception 'Účet neexistuje';
  end if;
end;
$$;

-- Admin: zmaže účet alebo zariadenie (svoj vlastný účet zmazať nedovolí)
create or replace function public.admin_zmaz(p_token uuid, p_typ text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not je_admin(p_token) then
    raise exception 'Nemáš oprávnenie administrátora';
  end if;
  if p_typ = 'ucet' then
    if exists (select 1 from ucty where id = p_id and token = p_token) then
      raise exception 'Svoj vlastný účet zmazať nemôžeš';
    end if;
    delete from ucty where id = p_id;
  elsif p_typ = 'zariadenie' then
    delete from zariadenia where id = p_id;
  else
    raise exception 'Neznámy typ';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- Oprávnenia: appka (rola anon) smie volať len tieto funkcie
-- ---------------------------------------------------------------------
revoke all on function public.je_admin(uuid)                      from public, anon, authenticated;
revoke all on function public.uloz_zariadenie(uuid, text, jsonb)  from public;
revoke all on function public.zmaz_zariadenie(uuid)               from public;
revoke all on function public.admin_prehlad(uuid)                 from public;
revoke all on function public.admin_pin(uuid, uuid, text)         from public;
revoke all on function public.admin_zmaz(uuid, text, uuid)        from public;
grant execute on function public.uloz_zariadenie(uuid, text, jsonb) to anon, authenticated;
grant execute on function public.zmaz_zariadenie(uuid)              to anon, authenticated;
grant execute on function public.admin_prehlad(uuid)                to anon, authenticated;
grant execute on function public.admin_pin(uuid, uuid, text)        to anon, authenticated;
grant execute on function public.admin_zmaz(uuid, text, uuid)       to anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Spravenie admina. Najprv sa v appke zaregistruj ako „Admin“,
--    potom spusti tento riadok (mená sa ukladajú malými písmenami):
-- ---------------------------------------------------------------------
update public.ucty set admin = true where meno = 'admin';
