-- What a percentage set's prescription came to when the workout finished.
--
-- A percentage load is resolved in the app from the lifter's 1RM, which
-- changes later, so a finished set kept what was lifted (actual_weight_kg)
-- but not what was prescribed. History then couldn't say a logged set
-- differed from its prescription ("was 149 lbs"). finish_workout already
-- receives the resolved loads in p_resolved; it now stores them on every
-- percentage set not skipped, logged or not. Fixed loads need no copy
-- (absolute_weight_kg), and open loads have nothing to resolve.
--
-- Logging-only, like actual_*: the copy RPCs list their columns, so a copy
-- or the next instance never carries it.

alter table public.workout_sets
  add column resolved_weight_kg numeric
    constraint workout_sets_resolved_weight_kg_check check (resolved_weight_kg >= 0);

comment on column public.workout_sets.resolved_weight_kg is
  'A percentage set''s prescribed load in kg as resolved when the workout finished; null otherwise.';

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
    -- A percentage set also keeps the load it resolved to, logged or not,
    -- so history can say "was 149 lbs" after the 1RM has moved on.
    update public.workout_sets ws
    set status = 'done',
        resolved_weight_kg = case
          when ws.weight_mode = 'percentage' then coalesce(
            (
              select (r ->> 'weight_kg')::numeric
              from jsonb_array_elements(coalesce(p_resolved, '[]'::jsonb)) r
              where (r ->> 'set_id')::uuid = ws.id
                and (r ->> 'weight_kg')::numeric >= 0
              limit 1
            ),
            ws.resolved_weight_kg
          )
        end,
        actual_reps = coalesce(ws.actual_reps, ws.target_reps),
        actual_weight_kg = coalesce(
          ws.actual_weight_kg,
          case ws.weight_mode
            when 'absolute' then ws.absolute_weight_kg
            when 'percentage' then (
              select (r ->> 'weight_kg')::numeric
              from jsonb_array_elements(coalesce(p_resolved, '[]'::jsonb)) r
              where (r ->> 'set_id')::uuid = ws.id
                and (r ->> 'weight_kg')::numeric >= 0
              limit 1
            )
          end
        )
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
