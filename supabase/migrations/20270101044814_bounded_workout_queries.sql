-- Reads that used to grow with every workout a lifter ever logged, made to
-- return only what the screen shows.

-- The Workouts list: one row per workout group, rather than every session of
-- it for the app to pick from. The row that stands for a group is its running
-- session, else the one ready to start, else the latest finished. Returns
-- rows of workouts, so PostgREST can embed their exercises. Workouts made by
-- a program run are left out: they show on the run.
create function public.list_workouts(p_archived boolean default false)
returns setof public.workouts
language sql
stable
security invoker
set search_path = ''
as $$
  select distinct on (w.workout_group_id) w.*
  from public.workouts w
  where w.user_id = (select auth.uid())
    and w.program_instance_id is null
    and w.is_archived = p_archived
  order by
    w.workout_group_id,
    case w.status
      when 'in_progress' then 0
      when 'paused' then 0
      when 'not_started' then 1
      else 2
    end,
    case when w.status = 'finished' then coalesce(w.finished_at, w.updated_at) end desc nulls last,
    w.date desc,
    w.id
$$;

revoke all on function public.list_workouts(boolean) from public, anon;
grant execute on function public.list_workouts(boolean) to authenticated;

-- "Your best set of 3 yet" compares with every set the lifter ever finished,
-- so the comparison happens here: the heaviest load done at each rep count,
-- for the lifts named. p_names are normalized names (normalize_exercise_name),
-- because the same lift can be on more than one exercise row.
create function public.best_weights_by_reps(p_names text[])
returns table (exercise_name text, reps int, weight_kg numeric)
language sql
stable
security invoker
set search_path = ''
as $$
  select public.normalize_exercise_name(e.name), s.actual_reps, max(s.actual_weight_kg)
  from public.workouts w
  join public.workout_exercises we on we.workout_id = w.id
  join public.exercises e on e.id = we.exercise_id
  join public.workout_sets s on s.workout_exercise_id = we.id
  where w.user_id = (select auth.uid())
    and w.status = 'finished'
    and s.status = 'done'
    and s.measure = 'reps'
    and s.actual_reps >= 2
    and s.actual_weight_kg is not null
    and public.normalize_exercise_name(e.name) = any (p_names)
  group by 1, 2
$$;

revoke all on function public.best_weights_by_reps(text[]) from public, anon;
grant execute on function public.best_weights_by_reps(text[]) to authenticated;

-- History a page at a time, the latest few, and the last 12 weeks.
create index idx_workouts_finished on public.workouts (user_id, finished_at desc, id)
  where status = 'finished';
