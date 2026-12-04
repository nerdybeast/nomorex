-- The 1RM each percentage set was resolved from when the workout finished.
--
-- A repeated workout shows how the lifter's 1RM for each lift has moved
-- since the last session ("1RM 110 kg · +10 kg since Dec 2"). The 1RM lives
-- in the app (latest PR, estimation formula), so it can't be recomputed for
-- a past day: finish_workout stores what the app passes in p_resolved
-- (one_rep_max_kg, one_rep_max_estimated) next to resolved_weight_kg, on
-- every percentage set not skipped. Logging-only, like actual_*: the copy
-- RPCs list their columns, so no copy carries it.

alter table public.workout_sets
  add column basis_one_rep_max_kg numeric
    constraint workout_sets_basis_one_rep_max_kg_check check (basis_one_rep_max_kg > 0),
  add column basis_one_rep_max_estimated boolean;

comment on column public.workout_sets.basis_one_rep_max_kg is
  'The 1RM in kg a percentage set was resolved from when the workout finished; null otherwise.';
comment on column public.workout_sets.basis_one_rep_max_estimated is
  'Whether basis_one_rep_max_kg was estimated from a multi-rep PR.';

create or replace function public.finish_workout(
  p_workout_id uuid,
  p_session_notes text,
  p_today date,
  p_resolved jsonb default '[]'::jsonb
) returns uuid
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_src public.workouts%rowtype := public.own_workout(p_workout_id);
begin
  if v_src.status in ('in_progress', 'paused') then
    -- Every set not skipped is done. A value the lifter logged is kept;
    -- anything missing comes from the prescription: the bottom of a rep
    -- range, the fixed load, or the resolved percentage load. An open-load
    -- set nobody logged keeps a null weight, since nothing was prescribed.
    -- A percentage set also keeps the load it resolved to and the 1RM that
    -- load came from, logged or not, so history can say "was 149 lbs" and
    -- the next session "+10 kg since Dec 2" after the 1RM has moved on.
    -- The app's entries for this workout's percentage sets: the load each
    -- resolved to and the 1RM it came from. A negative or malformed value
    -- is ignored rather than saved.
    with r as (
      select distinct on (set_id) set_id, weight_kg, one_rep_max_kg, one_rep_max_estimated
      from (
        select (e ->> 'set_id')::uuid as set_id,
               case when (e ->> 'weight_kg')::numeric >= 0 then (e ->> 'weight_kg')::numeric end as weight_kg,
               case when (e ->> 'one_rep_max_kg')::numeric > 0 then (e ->> 'one_rep_max_kg')::numeric end as one_rep_max_kg,
               coalesce((e ->> 'one_rep_max_estimated')::boolean, false) as one_rep_max_estimated
        from jsonb_array_elements(coalesce(p_resolved, '[]'::jsonb)) e
      ) x
      order by set_id
    )
    update public.workout_sets ws
    set status = 'done',
        actual_reps = coalesce(ws.actual_reps, ws.target_reps),
        actual_weight_kg = coalesce(
          ws.actual_weight_kg,
          case ws.weight_mode
            when 'absolute' then ws.absolute_weight_kg
            when 'percentage' then (select r.weight_kg from r where r.set_id = ws.id)
          end
        ),
        resolved_weight_kg = case
          when ws.weight_mode = 'percentage'
            then coalesce((select r.weight_kg from r where r.set_id = ws.id), ws.resolved_weight_kg)
        end,
        basis_one_rep_max_kg = case
          when ws.weight_mode = 'percentage'
            then coalesce((select r.one_rep_max_kg from r where r.set_id = ws.id), ws.basis_one_rep_max_kg)
        end,
        basis_one_rep_max_estimated = case
          when ws.weight_mode = 'percentage' and (select r.one_rep_max_kg from r where r.set_id = ws.id) is not null
            then (select r.one_rep_max_estimated from r where r.set_id = ws.id)
          when ws.weight_mode = 'percentage' then ws.basis_one_rep_max_estimated
        end
    from public.workout_exercises we
    where we.id = ws.workout_exercise_id
      and we.workout_id = v_src.id
      and ws.user_id = v_src.user_id
      and ws.status <> 'skipped';
  end if;

  perform public.finish_workout_session(p_workout_id, p_session_notes);

  if v_src.program_instance_id is not null then
    return null;
  end if;
  if exists (
    select 1 from public.workouts w
    where w.user_id = v_src.user_id
      and w.workout_group_id = v_src.workout_group_id
      and w.status in ('not_started', 'in_progress', 'paused')
  ) then
    return null;
  end if;

  return public.new_workout_from(v_src.id, v_src.title, p_today, v_src.workout_group_id);
end;
$$;
