-- A set's outcome on a live session, and a fixed record of what was lifted.
--
-- `completed boolean` couldn't tell "not done yet" from "skipped". It becomes
-- `status`: pending (nothing recorded), done or skipped. `logged_at` is when
-- the lifter saved the set themselves; it stays null for a set that was
-- assumed done as prescribed when the workout finished.
--
-- Most lifters never log a set: they start the workout, train, and finish.
-- So finishing assumes every set that wasn't logged or skipped was done as
-- prescribed, and writes that into actual_reps / actual_weight_kg. Writing
-- it down matters for percentage sets: the app resolves their load from the
-- lifter's current 1RM, so without a stored value the next PR would rewrite
-- every past workout. The app passes the loads it resolved (p_resolved),
-- because the 1RM and its formula live in the app.
--
-- Breaking change (drops `completed`), allowed until the public launch.

alter table public.workout_sets
  add column status text not null default 'pending'
    constraint workout_sets_status_check check (status in ('pending', 'done', 'skipped')),
  add column logged_at timestamptz;

update public.workout_sets set status = 'done' where completed;

alter table public.workout_sets drop column completed;

-- ---------------------------------------------------------------------------
-- finish_workout: now also records the sets assumed done as prescribed
-- ---------------------------------------------------------------------------

drop function if exists public.finish_workout(uuid, text, date);

-- p_resolved: [{"set_id": uuid, "weight_kg": number}], the load the app
-- resolved for each percentage set (the low end of a %1RM range). A set
-- missing from it keeps a null weight (no 1RM to resolve against).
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
    update public.workout_sets ws
    set status = 'done',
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
revoke execute on function public.finish_workout(uuid, text, date, jsonb) from public, anon;
grant execute on function public.finish_workout(uuid, text, date, jsonb) to authenticated;
