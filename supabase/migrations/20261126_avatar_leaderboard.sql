-- Ejecutar en SQL Editor; no modifica sets ni las marcas declaradas.
alter table public.profiles add column if not exists avatar_path text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('athlete-avatars', 'athlete-avatars', true, 2097152, array['image/jpeg', 'image/png'])
on conflict (id) do update set public = true, file_size_limit = 2097152,
  allowed_mime_types = array['image/jpeg', 'image/png'];

drop policy if exists athlete_avatars_insert on storage.objects;
drop policy if exists athlete_avatars_select on storage.objects;
create policy athlete_avatars_select on storage.objects for select to authenticated
using (bucket_id = 'athlete-avatars' and (storage.foldername(name))[1] = (select auth.uid()::text));
create policy athlete_avatars_insert on storage.objects for insert to authenticated
with check (bucket_id = 'athlete-avatars' and (storage.foldername(name))[1] = (select auth.uid()::text));
drop policy if exists athlete_avatars_update on storage.objects;
create policy athlete_avatars_update on storage.objects for update to authenticated
using (bucket_id = 'athlete-avatars' and (storage.foldername(name))[1] = (select auth.uid()::text))
with check (bucket_id = 'athlete-avatars' and (storage.foldername(name))[1] = (select auth.uid()::text));
drop policy if exists athlete_avatars_delete on storage.objects;
create policy athlete_avatars_delete on storage.objects for delete to authenticated
using (bucket_id = 'athlete-avatars' and (storage.foldername(name))[1] = (select auth.uid()::text));

-- Definer para leer solo datos públicos del ranking, incluso con RLS sobre series.
-- No expone correo, cuestionario ni métricas de IA.
create or replace function public.athlete_leaderboard()
returns table (athlete_id uuid, full_name text, avatar_path text,
  squat_kg numeric, bench_kg numeric, deadlift_kg numeric, total_kg numeric)
language sql stable security definer set search_path = ''
as $$
  with lifts as (
    select w.user_id, s.weight * (case when s.reps = 1 then 1::numeric
      else (1 + s.reps::numeric / 30) end) as estimated_rm,
      case
        when lower(e.name) like '%squat%' or lower(e.name) like '%sentadilla%' then 'sq'
        when lower(e.name) like '%bench%' or lower(e.name) like '%banca%' then 'bp'
        when lower(e.name) like '%deadlift%' or lower(e.name) like '%muerto%' then 'dl'
      end as lift
    from public.sets s
    join public.workouts w on w.id = s.workout_id
    join public.exercises e on e.id = s.exercise_id
    where s.status = 'completed' and s.weight > 0 and s.reps between 1 and 10
  ), best as (
    select user_id,
      max(estimated_rm) filter (where lift = 'sq') as sq,
      max(estimated_rm) filter (where lift = 'bp') as bp,
      max(estimated_rm) filter (where lift = 'dl') as dl
    from lifts where lift is not null group by user_id
  )
  select p.id, coalesce(nullif(trim(p.full_name), ''), 'Atleta'), p.avatar_path,
    coalesce(b.sq, 0), coalesce(b.bp, 0), coalesce(b.dl, 0),
    coalesce(b.sq, 0) + coalesce(b.bp, 0) + coalesce(b.dl, 0)
  from public.profiles p join best b on b.user_id = p.id
  where p.is_coach is false and auth.uid() is not null
  order by 7 desc, 2, 1;
$$;
revoke all on function public.athlete_leaderboard() from public, anon;
grant execute on function public.athlete_leaderboard() to authenticated;
notify pgrst, 'reload schema';
