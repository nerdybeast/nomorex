-- Start and finish times the lifter corrected on the Finish screen (#254).
--
-- finish_workout and finish_workout_session take optional times. Without
-- them nothing changes: the workout keeps its start and finishes when it was
-- paused, so an app version that doesn't send them works as before.
--
-- The old signatures are dropped rather than overloaded, because PostgREST
-- can't choose between two functions that both match a call. finish_workout's
-- body is otherwise the one from 20261205200637_set_measures.sql.

drop function public.finish_workout(uuid, text, date, jsonb);
drop function public.finish_workout_session(uuid, text);

-- finished_at falls back to paused_at when already paused (the freeze instant
-- from an implicit or explicit pause), so time spent on the Finish screen
-- writing notes is never counted as workout duration, then to now().
--
-- Corrected times come from the device, so they're checked here: the finish
-- must be after the start and not in the future. A phone clock can run a
-- little fast, so up to 5 minutes ahead is taken as now. Only the total time
-- paused is stored, not when: if the corrected times leave no room for it,
-- the pauses fell outside them and it goes to 0.
create function public.finish_workout_session(
  p_workout_id uuid,
  p_session_notes text,
  p_started_at timestamptz default null,
  p_finished_at timestamptz default null
) returns void
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_edited boolean := p_started_at is not null or p_finished_at is not null;
  v_workout public.workouts%rowtype;
  v_started timestamptz;
  v_finished timestamptz;
begin
  select * into v_workout from public.workouts
  where id = p_workout_id
    and user_id = (select auth.uid())
    and status in ('in_progress', 'paused')
  for update;
  if not found then
    return;
  end if;

  if p_finished_at > now() + interval '5 minutes' then
    raise exception 'invalid_times: the finish time is in the future' using errcode = 'P0001';
  end if;
  v_started := coalesce(p_started_at, v_workout.started_at);
  -- least() skips nulls, so it can't be used on an absent p_finished_at.
  v_finished := case
    when p_finished_at is not null then least(p_finished_at, now())
    when v_workout.status = 'paused' then v_workout.paused_at
    else now()
  end;
  if v_edited and v_finished <= v_started then
    raise exception 'invalid_times: the finish time must be after the start time' using errcode = 'P0001';
  end if;

  update public.workouts
  set status = 'finished',
      started_at = v_started,
      finished_at = v_finished,
      total_paused_seconds = case
        when v_edited and total_paused_seconds >= extract(epoch from (v_finished - v_started)) then 0
        else total_paused_seconds
      end,
      paused_at = null,
      session_notes = p_session_notes
  where id = v_workout.id;
end;
$$;

create function public.finish_workout(
  p_workout_id uuid,
  p_session_notes text,
  p_today date,
  p_resolved jsonb default '[]'::jsonb,
  p_started_at timestamptz default null,
  p_finished_at timestamptz default null
) returns uuid
language plpgsql
security invoker
set search_path = public, pg_temp
as $function$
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
        -- A time, distance or calories set fills its own column from the
        -- bottom of its range. The score is never filled: there's nothing
        -- to infer a time from.
        actual_duration_s = coalesce(
          ws.actual_duration_s, case when ws.measure = 'time' then ws.target_amount end
        ),
        actual_distance_m = coalesce(
          ws.actual_distance_m, case when ws.measure = 'distance' then ws.target_amount end
        ),
        actual_calories = coalesce(
          ws.actual_calories, case when ws.measure = 'calories' then ws.target_amount end
        ),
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

  perform public.finish_workout_session(p_workout_id, p_session_notes, p_started_at, p_finished_at);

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
$function$;

revoke execute on function public.finish_workout_session(uuid, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.finish_workout_session(uuid, text, timestamptz, timestamptz) to authenticated;
revoke execute on function public.finish_workout(uuid, text, date, jsonb, timestamptz, timestamptz) from public, anon;
grant execute on function public.finish_workout(uuid, text, date, jsonb, timestamptz, timestamptz) to authenticated;
