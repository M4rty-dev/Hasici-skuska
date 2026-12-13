-- Tabuľka na zálohu pokroku – jeden riadok na používateľa
create table if not exists public.progress (
  user_id uuid primary key references auth.users (id) on delete cascade,
  data jsonb not null,
  updated_at timestamptz not null default now()
);

-- Row Level Security: každý vidí a mení len svoj vlastný riadok
alter table public.progress enable row level security;

create policy "vlastny pokrok - citanie" on public.progress
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "vlastny pokrok - vlozenie" on public.progress
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "vlastny pokrok - uprava" on public.progress
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Prístup cez Data API len pre prihlásených (neprihlásení nemajú nič)
grant select, insert, update on public.progress to authenticated;
revoke all on public.progress from anon;
