-- Save a workout the lifter already did as finished, in one step (#267, stage
-- 1 of #266).
--
-- The workout hasn't been started. This gives it the times it was done at,
-- logs the sets the lifter told us about and hands the rest to
-- finish_workout, which fills in the other sets as prescribed, checks the
-- times and makes the next instance. It's one transaction, so a failure
-- leaves the workout not started rather than running.
--
-- p_date is the lifter's local day the workout was done, which the server
-- can't work out from the times. p_today dates the next instance.
--
-- p_logged is an array of the sets the lifter gave a result for:
--   {"set_id": "...", "status": "done" | "skipped", "reps": 5,
--    "weight_kg": 100, "rpe": 9, "duration_s": 60, "distance_m": 400,
--    "calories": 20}
-- Only set_id is required: status is "done" when absent, and a done set's
-- missing reps, amount or weight comes from the prescription. A skipped set
-- keeps no values. logged_at is the finish time rather than now, so sets
-- entered a week late don't read as this week's.
--
-- p_title and p_notes (the description) change the workout before its next
-- instance is copied from it. Null keeps what's there, and so does a blank
-- title; a blank description clears it.
--
-- Returns the next instance's id, or null when there is none (a program
-- run's workout), like finish_workout.
create function public.log_finished_workout(
  p_workout_id uuid,
  p_started_at timestamptz,
  p_finished_at timestamptz,
  p_date date,
  p_today date,
  p_session_notes text default null,
  p_resolved jsonb default '[]'::jsonb,
  p_logged jsonb default '[]'::jsonb,
  p_title text default null,
  p_notes text default null
) returns uuid
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_src public.workouts%rowtype := public.own_workout(p_workout_id);
  v_logged jsonb := coalesce(p_logged, '[]'::jsonb);
  v_updated integer;
begin
  -- finish_workout reads a missing time as "keep what was recorded", but
  -- nothing was recorded here.
  if p_started_at is null or p_finished_at is null or p_date is null then
    raise exception 'invalid_times: a date, start time and finish time are required' using errcode = 'P0001';
  end if;
  if v_src.is_archived then
    raise exception 'archived: restore the workout first' using errcode = 'P0001';
  end if;
  -- Only one session of a workout can be live, and this one is for a moment.
  if exists (
    select 1 from public.workouts w
    where w.user_id = v_src.user_id
      and w.workout_group_id = v_src.workout_group_id
      and w.id <> v_src.id
      and w.status in ('in_progress', 'paused')
  ) then
    raise exception 'already_started: another session of this workout is in progress' using errcode = 'P0001';
  end if;

  -- The status is checked by the update itself, so a second save sent at the
  -- same time waits for the first and is then refused.
  update public.workouts
  set status = 'in_progress',
      started_at = p_started_at,
      date = p_date,
      title = coalesce(nullif(btrim(p_title), ''), title),
      notes = case when p_notes is null then notes else nullif(btrim(p_notes), '') end
  where id = v_src.id
    and status = 'not_started';
  if not found then
    raise exception 'already_started: this workout has already been started' using errcode = 'P0001';
  end if;

  update public.workout_sets ws
  set status = l.status,
      actual_reps = case when l.status = 'done' then l.reps end,
      actual_weight_kg = case when l.status = 'done' then l.weight_kg end,
      actual_rpe = case when l.status = 'done' then l.rpe end,
      actual_duration_s = case when l.status = 'done' then l.duration_s end,
      actual_distance_m = case when l.status = 'done' then l.distance_m end,
      actual_calories = case when l.status = 'done' then l.calories end,
      logged_at = least(p_finished_at, now())
  from (
    select x.set_id, coalesce(x.status, 'done') as status, x.reps, x.weight_kg, x.rpe,
           x.duration_s, x.distance_m, x.calories
    from jsonb_to_recordset(v_logged) as x(
      set_id uuid, status text, reps integer, weight_kg numeric, rpe numeric,
      duration_s numeric, distance_m numeric, calories numeric
    )
  ) l, public.workout_exercises we
  where ws.id = l.set_id
    and we.id = ws.workout_exercise_id
    and we.workout_id = v_src.id
    and ws.user_id = v_src.user_id
    and l.status in ('done', 'skipped');
  get diagnostics v_updated = row_count;
  -- A set from another workout, one deleted since, one listed twice or an
  -- unknown status: refuse rather than quietly lose a result.
  if v_updated <> jsonb_array_length(v_logged) then
    raise exception 'invalid_sets: a logged set does not match this workout' using errcode = 'P0001';
  end if;

  return public.finish_workout(v_src.id, p_session_notes, p_today, p_resolved, p_started_at, p_finished_at);
end;
$$;

revoke execute on function public.log_finished_workout(uuid, timestamptz, timestamptz, date, date, text, jsonb, jsonb, text, text)
  from public, anon;
grant execute on function public.log_finished_workout(uuid, timestamptz, timestamptz, date, date, text, jsonb, jsonb, text, text)
  to authenticated;
