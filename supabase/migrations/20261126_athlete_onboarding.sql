-- Ejecutar antes de instalar la app con el nuevo onboarding.
-- Las filas existentes quedan exentas; solo los perfiles nuevos requieren evaluación.
alter table public.profiles add column if not exists onboarding_required boolean not null default false;
alter table public.profiles alter column onboarding_required set default true;

create table if not exists public.athlete_assessments (
  athlete_id uuid primary key references public.profiles(id) on delete cascade,
  has_powerlifting_experience boolean not null,
  sedentary_level integer check (sedentary_level between 1 and 5),
  exercised_before boolean,
  familiar_with_weights boolean,
  days_per_week integer check (days_per_week between 1 and 7),
  has_equipment boolean,
  declared_sq_kg numeric check (declared_sq_kg > 0),
  declared_bp_kg numeric check (declared_bp_kg > 0),
  declared_dl_kg numeric check (declared_dl_kg > 0),
  created_at timestamptz not null default now(),
  constraint assessment_branch check (
    (has_powerlifting_experience and declared_sq_kg is not null and declared_bp_kg is not null and declared_dl_kg is not null)
    or (not has_powerlifting_experience and sedentary_level is not null and exercised_before is not null
      and familiar_with_weights is not null and days_per_week is not null and has_equipment is not null)
  )
);
alter table public.athlete_assessments enable row level security;
grant select, insert, update on public.athlete_assessments to authenticated;
drop policy if exists athlete_assessments_owner on public.athlete_assessments;
create policy athlete_assessments_owner on public.athlete_assessments for all to authenticated
  using (athlete_id = auth.uid()) with check (athlete_id = auth.uid());
alter table public.mobility_blocks add column if not exists soreness integer check (soreness between 1 and 5);
notify pgrst, 'reload schema';
