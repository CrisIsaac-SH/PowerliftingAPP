-- Complementos de la agenda. No se mezclan con sets ni cuentan para el 1RM.
create table if not exists public.mobility_blocks (
  id uuid primary key default gen_random_uuid(),
  athlete_id uuid not null references public.profiles(id) on delete cascade,
  date date not null,
  kind text not null check (kind in ('warmup', 'stretching')),
  title text not null,
  items jsonb not null check (jsonb_typeof(items) = 'array'),
  completed boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists mobility_blocks_athlete_date on public.mobility_blocks(athlete_id, date);
alter table public.mobility_blocks enable row level security;
grant select, insert, update, delete on public.mobility_blocks to authenticated;
drop policy if exists mobility_blocks_owner on public.mobility_blocks;
create policy mobility_blocks_owner on public.mobility_blocks for all to authenticated
  using (athlete_id = auth.uid()) with check (athlete_id = auth.uid());

-- Actualiza la caché REST al ejecutar desde el SQL Editor.
notify pgrst, 'reload schema';
