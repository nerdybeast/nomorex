-- A set remembers the distance unit it was written in.
--
-- An imported "Warm Up · 1 Mile" was stored as 1609.344 m and then shown in
-- the lifter's unit, "1.61 km". distance_unit records the system a set's
-- distance was written in ('metric': m and km; 'imperial': yd and mi), so it
-- reads as written everywhere, beside "600 m" sets in the same workout.
-- Distances stay stored in meters; only the unit they show in is recorded.
-- Null follows the exercise's unit (exercises.distance_unit), then the
-- lifter's (profiles.distance_unit), as every set did before.
--
-- It's a prescription column, so every function that copies or rewrites set
-- prescriptions carries it. Each below starts from its newest definition:
--   copy_workout_tree, copy_workout, _copy_program_session_contents,
--   copy_program, start_program, replace_program_set_group,
--   replace_workout_set_group      20261205200637_set_measures.sql
--   ai_import_exercise_sets (one more column, so dropped and created again),
--   ai_import_create_workout, ai_import_create_program
--                                  20261205223708_import_set_measures.sql
-- Nothing else in them changed.

alter table public.workout_sets
  add column distance_unit text,
  add constraint workout_sets_distance_unit_check
    check (distance_unit is null or distance_unit in ('metric', 'imperial'));

alter table public.program_sets
  add column distance_unit text,
  add constraint program_sets_distance_unit_check
    check (distance_unit is null or distance_unit in ('metric', 'imperial'));

CREATE OR REPLACE FUNCTION public.copy_workout_tree(p_source_workout_id uuid, p_target_workout_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if (select count(*) from public.workouts w
      where w.id in (p_source_workout_id, p_target_workout_id)
        and w.user_id = v_user_id) <> 2 then
    raise exception 'not_found: workout is not available' using errcode = 'P0001';
  end if;

  with src_ex as (
    select we.*, gen_random_uuid() as new_id
    from public.workout_exercises we
    where we.workout_id = p_source_workout_id
  ), ins_ex as (
    insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position, notes)
    select new_id, p_target_workout_id, v_user_id, exercise_id, position, notes
    from src_ex
  )
  insert into public.workout_sets (
    workout_exercise_id, user_id, position, target_reps, target_reps_max,
    weight_mode, percentage, percentage_max, absolute_weight_kg,
    rpe_min, rpe_max, basis_exercise_id, note, set_type,
    measure, target_amount, target_amount_max, score_measure, distance_unit
  )
  select
    se.new_id, v_user_id, ws.position, ws.target_reps, ws.target_reps_max,
    ws.weight_mode, ws.percentage, ws.percentage_max, ws.absolute_weight_kg,
    ws.rpe_min, ws.rpe_max, ws.basis_exercise_id, ws.note, ws.set_type,
    ws.measure, ws.target_amount, ws.target_amount_max, ws.score_measure, ws.distance_unit
  from public.workout_sets ws
  join src_ex se on se.id = ws.workout_exercise_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.copy_workout(p_source_workout_id uuid, p_today date, p_start boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_src public.workouts%rowtype;
  v_new_id uuid;
  v_map jsonb := '{}'::jsonb;
  v_exercise_id uuid;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;

  select * into v_src from public.workouts w where w.id = p_source_workout_id;
  if not found then
    raise exception 'not_found: workout % is not available', p_source_workout_id
      using errcode = 'P0001';
  end if;
  if v_src.user_id = v_user_id then
    raise exception 'own_content: workout % is already yours', p_source_workout_id
      using errcode = 'P0001';
  end if;
  if not v_src.is_public then
    raise exception 'not_found: workout % is not available', p_source_workout_id
      using errcode = 'P0001';
  end if;
  if v_src.is_archived then
    raise exception 'archived: workout % is archived', p_source_workout_id
      using errcode = 'P0001';
  end if;
  if v_src.is_copy then
    raise exception 'source_is_copy: workout % is itself a copy', p_source_workout_id
      using errcode = 'P0001';
  end if;

  -- Resolve each distinct exercise once (SC-006: no duplicate custom rows).
  for v_exercise_id in
    select we.exercise_id
    from public.workout_exercises we
    where we.workout_id = v_src.id
    union
    select ws.basis_exercise_id
    from public.workout_sets ws
    join public.workout_exercises we on we.id = ws.workout_exercise_id
    where we.workout_id = v_src.id and ws.basis_exercise_id is not null
  loop
    v_map := v_map || jsonb_build_object(
      v_exercise_id::text, public.map_exercise_for_viewer(v_exercise_id));
  end loop;

  insert into public.workouts (
    user_id, title, date, notes, is_public,
    is_copy, copied_from_user_id, copied_from_display_name, copied_from_workout_id
  ) values (
    v_user_id, v_src.title, p_today, v_src.notes, false,
    true, v_src.user_id,
    (select p.display_name from public.profiles p where p.id = v_src.user_id),
    v_src.id
  )
  returning id into v_new_id;

  -- Template columns only: completed/actual_* stay at their defaults (FR-006).
  with src_ex as (
    select we.*, gen_random_uuid() as new_id
    from public.workout_exercises we
    where we.workout_id = v_src.id
  ), ins_ex as (
    insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position, notes)
    select new_id, v_new_id, v_user_id, (v_map ->> exercise_id::text)::uuid, position, notes
    from src_ex
  )
  insert into public.workout_sets (
    workout_exercise_id, user_id, position, target_reps, target_reps_max,
    weight_mode, percentage, percentage_max, absolute_weight_kg,
    rpe_min, rpe_max, basis_exercise_id, note, set_type,
    measure, target_amount, target_amount_max, score_measure, distance_unit
  )
  select
    se.new_id, v_user_id, ws.position, ws.target_reps, ws.target_reps_max,
    ws.weight_mode, ws.percentage, ws.percentage_max, ws.absolute_weight_kg,
    ws.rpe_min, ws.rpe_max,
    (v_map ->> ws.basis_exercise_id::text)::uuid, ws.note, ws.set_type,
    ws.measure, ws.target_amount, ws.target_amount_max, ws.score_measure, ws.distance_unit
  from public.workout_sets ws
  join src_ex se on se.id = ws.workout_exercise_id;

  if p_start then
    perform public.start_workout_session(v_new_id);
  end if;

  return v_new_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public._copy_program_session_contents(p_source_session_id uuid, p_target_session_id uuid, p_user_id uuid)
 RETURNS void
 LANGUAGE sql
 SET search_path TO ''
AS $function$
  with tgt as (
    select s.program_day_id from public.program_sessions s where s.id = p_target_session_id
  ), src_ex as (
    select pe.*, gen_random_uuid() as new_id
    from public.program_exercises pe
    -- Only the caller's own rows: reading a public program's rows and
    -- re-inserting them would skip copy_program's attribution.
    where pe.program_session_id = p_source_session_id and pe.user_id = (select auth.uid())
  ), ins_ex as (
    insert into public.program_exercises (
      id, program_day_id, program_session_id, user_id, exercise_id, position, notes
    )
    select ex.new_id, tgt.program_day_id, p_target_session_id, p_user_id, ex.exercise_id, ex.position, ex.notes
    from src_ex ex cross join tgt
  )
  insert into public.program_sets (
    program_exercise_id, user_id, position, target_reps, target_reps_max,
    weight_mode, percentage, percentage_max, absolute_weight_kg,
    rpe_min, rpe_max, basis_exercise_id, note, set_type,
    measure, target_amount, target_amount_max, score_measure, distance_unit
  )
  select
    ex.new_id, p_user_id, ps.position, ps.target_reps, ps.target_reps_max,
    ps.weight_mode, ps.percentage, ps.percentage_max, ps.absolute_weight_kg,
    ps.rpe_min, ps.rpe_max, ps.basis_exercise_id, ps.note, ps.set_type,
    ps.measure, ps.target_amount, ps.target_amount_max, ps.score_measure, ps.distance_unit
  from public.program_sets ps
  join src_ex ex on ex.id = ps.program_exercise_id;
$function$;

CREATE OR REPLACE FUNCTION public.copy_program(p_source_program_id uuid, p_start_date date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_src public.programs%rowtype;
  v_new_id uuid;
  v_instance_id uuid;
  v_map jsonb := '{}'::jsonb;
  v_exercise_id uuid;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;

  select * into v_src from public.programs p where p.id = p_source_program_id;
  if not found then
    raise exception 'not_found: program % is not available', p_source_program_id
      using errcode = 'P0001';
  end if;
  if v_src.user_id = v_user_id then
    raise exception 'own_content: program % is already yours', p_source_program_id
      using errcode = 'P0001';
  end if;
  if not v_src.is_public then
    raise exception 'not_found: program % is not available', p_source_program_id
      using errcode = 'P0001';
  end if;
  -- programs_select does not hide archived rows, so this must be explicit.
  if v_src.is_archived then
    raise exception 'archived: program % is archived', p_source_program_id
      using errcode = 'P0001';
  end if;
  if v_src.is_copy then
    raise exception 'source_is_copy: program % is itself a copy', p_source_program_id
      using errcode = 'P0001';
  end if;

  for v_exercise_id in
    select pe.exercise_id
    from public.program_exercises pe
    join public.program_days pd on pd.id = pe.program_day_id
    where pd.program_id = v_src.id
    union
    select ps.basis_exercise_id
    from public.program_sets ps
    join public.program_exercises pe on pe.id = ps.program_exercise_id
    join public.program_days pd on pd.id = pe.program_day_id
    where pd.program_id = v_src.id and ps.basis_exercise_id is not null
  loop
    v_map := v_map || jsonb_build_object(
      v_exercise_id::text, public.map_exercise_for_viewer(v_exercise_id));
  end loop;

  insert into public.programs (
    user_id, name, description, is_public, is_archived,
    is_copy, copied_from_user_id, copied_from_display_name, copied_from_program_id
  ) values (
    v_user_id, v_src.name, v_src.description, false, false,
    true, v_src.user_id,
    (select p.display_name from public.profiles p where p.id = v_src.user_id),
    v_src.id
  )
  returning id into v_new_id;

  with src_wk as (
    select pw.*, gen_random_uuid() as new_id
    from public.program_weeks pw
    where pw.program_id = v_src.id
  ), ins_wk as (
    insert into public.program_weeks (id, program_id, user_id, week_number, label, notes, position)
    select new_id, v_new_id, v_user_id, week_number, label, notes, position
    from src_wk
  ), src_dy as (
    select pd.*, gen_random_uuid() as new_id, wk.new_id as new_week_id
    from public.program_days pd
    join src_wk wk on wk.id = pd.program_week_id
  ), ins_dy as (
    insert into public.program_days (
      id, program_id, program_week_id, user_id, day_number, title, is_rest_day, notes, position
    )
    select new_id, v_new_id, new_week_id, v_user_id, day_number, title, is_rest_day, notes, position
    from src_dy
  ), src_ss as (
    select ss.*, gen_random_uuid() as new_id, dy.new_id as new_day_id
    from public.program_sessions ss
    join src_dy dy on dy.id = ss.program_day_id
  ), ins_ss as (
    insert into public.program_sessions (id, program_day_id, user_id, title, notes, position)
    select new_id, new_day_id, v_user_id, title, notes, position
    from src_ss
  ), src_ex as (
    select pe.*, gen_random_uuid() as new_id, ss.new_day_id, ss.new_id as new_session_id
    from public.program_exercises pe
    join src_ss ss on ss.id = pe.program_session_id
  ), ins_ex as (
    insert into public.program_exercises (
      id, program_day_id, program_session_id, user_id, exercise_id, position, notes
    )
    select new_id, new_day_id, new_session_id, v_user_id,
      (v_map ->> exercise_id::text)::uuid, position, notes
    from src_ex
  )
  insert into public.program_sets (
    program_exercise_id, user_id, position, target_reps, target_reps_max,
    weight_mode, percentage, percentage_max, absolute_weight_kg,
    rpe_min, rpe_max, basis_exercise_id, note, set_type,
    measure, target_amount, target_amount_max, score_measure, distance_unit
  )
  select
    ex.new_id, v_user_id, ps.position, ps.target_reps, ps.target_reps_max,
    ps.weight_mode, ps.percentage, ps.percentage_max, ps.absolute_weight_kg,
    ps.rpe_min, ps.rpe_max,
    (v_map ->> ps.basis_exercise_id::text)::uuid, ps.note, ps.set_type,
    ps.measure, ps.target_amount, ps.target_amount_max, ps.score_measure, ps.distance_unit
  from public.program_sets ps
  join src_ex ex on ex.id = ps.program_exercise_id;

  if p_start_date is not null then
    v_instance_id := public.start_program(v_new_id, p_start_date);
  end if;

  return jsonb_build_object('program_id', v_new_id, 'instance_id', v_instance_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.start_program(p_program_id uuid, p_start_date date)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_instance_id uuid;
  v_program public.programs%rowtype;
  v_day record;
  v_session record;
  v_session_count integer;
  v_workout_id uuid;
  v_exercise record;
  v_workout_exercise_id uuid;
  v_set record;
begin
  if v_user_id is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_program
  from public.programs p
  where p.id = p_program_id and p.user_id = v_user_id;

  if not found then
    raise exception 'Program % not found for the current user', p_program_id;
  end if;

  insert into public.program_instances (program_id, user_id, started_at)
  values (p_program_id, v_user_id, p_start_date)
  returning id into v_instance_id;

  -- Each week is 7 calendar days, empty weeks included: a day lands on
  -- start + 7 × week index + its place in the week (both 0-based, by
  -- position). Matches Program.fromJson's dayOffset client-side.
  for v_day in
    select pd.*,
      wk.week_index * 7
        + (row_number() over (partition by pd.program_week_id order by pd.position) - 1)::integer
        as day_offset
    from public.program_days pd
    join (
      select pw.id, (row_number() over (order by pw.position, pw.week_number) - 1)::integer as week_index
      from public.program_weeks pw
      where pw.program_id = p_program_id
    ) wk on wk.id = pd.program_week_id
    where pd.program_id = p_program_id
    order by wk.week_index, pd.position
  loop
    select count(*) into v_session_count
    from public.program_sessions ps where ps.program_day_id = v_day.id;

    for v_session in
      select s.id, s.title, s.notes, s.n
      from (
        select ps.id, ps.title, ps.notes,
          row_number() over (order by ps.position)::integer as n
        from public.program_sessions ps
        where ps.program_day_id = v_day.id
      ) s
      union all
      select null::uuid, null::text, null::text, 1
      where v_session_count = 0
      order by 4
    loop
      insert into public.workouts (
        user_id, title, date, notes, program_instance_id, program_day_id, program_session_id,
        is_copy, is_imported, copied_from_user_id, copied_from_display_name, copied_from_program_id
      )
      values (
        v_user_id,
        case when v_session_count > 1
          then v_day.title || ' · ' || coalesce(nullif(trim(v_session.title), ''), 'Session ' || v_session.n)
          else v_day.title
        end,
        p_start_date + v_day.day_offset,
        nullif(concat_ws(E'\n', nullif(trim(v_day.notes), ''), nullif(trim(v_session.notes), '')), ''),
        v_instance_id,
        v_day.id,
        v_session.id,
        v_program.is_copy,
        v_program.is_imported,
        v_program.copied_from_user_id,
        v_program.copied_from_display_name,
        v_program.copied_from_program_id
      )
      returning id into v_workout_id;

      if not v_day.is_rest_day and v_session.id is not null then
        for v_exercise in
          select pe.*
          from public.program_exercises pe
          where pe.program_session_id = v_session.id
          order by pe.position
        loop
          insert into public.workout_exercises (workout_id, user_id, exercise_id, position, notes)
          values (v_workout_id, v_user_id, v_exercise.exercise_id, v_exercise.position, v_exercise.notes)
          returning id into v_workout_exercise_id;

          for v_set in
            select ps.*
            from public.program_sets ps
            where ps.program_exercise_id = v_exercise.id
            order by ps.position
          loop
            insert into public.workout_sets (
              workout_exercise_id, user_id, position, target_reps, target_reps_max,
              weight_mode, percentage, percentage_max, absolute_weight_kg,
              rpe_min, rpe_max, basis_exercise_id, note, set_type,
              measure, target_amount, target_amount_max, score_measure, distance_unit
            ) values (
              v_workout_exercise_id, v_user_id, v_set.position, v_set.target_reps,
              v_set.target_reps_max, v_set.weight_mode, v_set.percentage,
              v_set.percentage_max, v_set.absolute_weight_kg,
              v_set.rpe_min, v_set.rpe_max, v_set.basis_exercise_id, v_set.note,
              v_set.set_type, v_set.measure, v_set.target_amount,
              v_set.target_amount_max, v_set.score_measure, v_set.distance_unit
            );
          end loop;
        end loop;
      end if;
    end loop;
  end loop;

  return v_instance_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.replace_program_set_group(p_set_ids uuid[], p_count integer, p_set jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_exercise_id uuid;
  v_found integer;
  v_lo integer;
  v_hi integer;
  v_k integer := coalesce(cardinality(p_set_ids), 0);
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if v_k = 0 or p_count is null or p_count < 0 then
    raise exception 'invalid_argument: a group needs its sets and a count of 0 or more'
      using errcode = 'P0001';
  end if;

  select count(*), min(s.program_exercise_id::text)::uuid, min(s.position), max(s.position)
  into v_found, v_exercise_id, v_lo, v_hi
  from public.program_sets s
  where s.id = any(p_set_ids) and s.user_id = v_user_id;
  if v_found <> v_k then
    raise exception 'not_found: some of these sets are not available' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.program_sets s
    where s.id = any(p_set_ids) and s.program_exercise_id <> v_exercise_id
  ) then
    raise exception 'invalid_group: the sets belong to different exercises' using errcode = 'P0001';
  end if;
  -- Consecutive: no other set of the exercise sits inside the group's range.
  if exists (
    select 1 from public.program_sets s
    where s.program_exercise_id = v_exercise_id
      and s.position between v_lo and v_hi
      and not (s.id = any(p_set_ids))
  ) then
    raise exception 'invalid_group: the sets are not next to each other' using errcode = 'P0001';
  end if;

  delete from public.program_sets s where s.id = any(p_set_ids);

  -- program_sets.position has no unique constraint, so one pass is safe.
  -- After it, later sets sit above the slots the new rows take.
  update public.program_sets
  set position = position + (p_count - v_k)
  where program_exercise_id = v_exercise_id and position > v_hi;

  insert into public.program_sets (
    program_exercise_id, user_id, position, target_reps, target_reps_max,
    weight_mode, percentage, percentage_max, absolute_weight_kg,
    rpe_min, rpe_max, basis_exercise_id, note, set_type,
    measure, target_amount, target_amount_max, score_measure, distance_unit
  )
  select
    v_exercise_id, v_user_id, v_lo + g.i,
    (p_set ->> 'target_reps')::integer,
    (p_set ->> 'target_reps_max')::integer,
    p_set ->> 'weight_mode',
    (p_set ->> 'percentage')::numeric,
    (p_set ->> 'percentage_max')::numeric,
    (p_set ->> 'absolute_weight_kg')::numeric,
    (p_set ->> 'rpe_min')::numeric,
    (p_set ->> 'rpe_max')::numeric,
    (p_set ->> 'basis_exercise_id')::uuid,
    p_set ->> 'note',
    -- Absent from a prescription sent by an app version that predates set
    -- types: the group stays working sets, as it was.
    coalesce(p_set ->> 'set_type', 'working'),
    -- Absent from a prescription sent by an app version that predates
    -- measures: the group stays reps, as it was.
    coalesce(p_set ->> 'measure', 'reps'),
    (p_set ->> 'target_amount')::numeric,
    (p_set ->> 'target_amount_max')::numeric,
    p_set ->> 'score_measure',
    p_set ->> 'distance_unit'
  from generate_series(0, p_count - 1) as g(i);
end;
$function$;

CREATE OR REPLACE FUNCTION public.replace_workout_set_group(p_set_ids uuid[], p_count integer, p_set jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_exercise_id uuid;
  v_found integer;
  v_lo integer;
  v_hi integer;
  v_k integer := coalesce(cardinality(p_set_ids), 0);
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if v_k = 0 or p_count is null or p_count < 0 then
    raise exception 'invalid_argument: a group needs its sets and a count of 0 or more'
      using errcode = 'P0001';
  end if;

  select count(*), min(s.workout_exercise_id::text)::uuid, min(s.position), max(s.position)
  into v_found, v_exercise_id, v_lo, v_hi
  from public.workout_sets s
  where s.id = any(p_set_ids) and s.user_id = v_user_id;
  if v_found <> v_k then
    raise exception 'not_found: some of these sets are not available' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.workout_sets s
    where s.id = any(p_set_ids) and s.workout_exercise_id <> v_exercise_id
  ) then
    raise exception 'invalid_group: the sets belong to different exercises' using errcode = 'P0001';
  end if;
  -- Consecutive: no other set of the exercise sits inside the group's range.
  if exists (
    select 1 from public.workout_sets s
    where s.workout_exercise_id = v_exercise_id
      and s.position between v_lo and v_hi
      and not (s.id = any(p_set_ids))
  ) then
    raise exception 'invalid_group: the sets are not next to each other' using errcode = 'P0001';
  end if;

  delete from public.workout_sets s where s.id = any(p_set_ids);

  -- workout_sets.position has no unique constraint, so one pass is safe.
  -- After it, later sets sit above the slots the new rows take.
  update public.workout_sets
  set position = position + (p_count - v_k)
  where workout_exercise_id = v_exercise_id and position > v_hi;

  insert into public.workout_sets (
    workout_exercise_id, user_id, position, target_reps, target_reps_max,
    weight_mode, percentage, percentage_max, absolute_weight_kg,
    rpe_min, rpe_max, basis_exercise_id, note, set_type,
    measure, target_amount, target_amount_max, score_measure, distance_unit
  )
  select
    v_exercise_id, v_user_id, v_lo + g.i,
    (p_set ->> 'target_reps')::integer,
    (p_set ->> 'target_reps_max')::integer,
    p_set ->> 'weight_mode',
    (p_set ->> 'percentage')::numeric,
    (p_set ->> 'percentage_max')::numeric,
    (p_set ->> 'absolute_weight_kg')::numeric,
    (p_set ->> 'rpe_min')::numeric,
    (p_set ->> 'rpe_max')::numeric,
    (p_set ->> 'basis_exercise_id')::uuid,
    p_set ->> 'note',
    coalesce(p_set ->> 'set_type', 'working'),
    -- Absent from a prescription sent by an app version that predates
    -- measures: the group stays reps, as it was.
    coalesce(p_set ->> 'measure', 'reps'),
    (p_set ->> 'target_amount')::numeric,
    (p_set ->> 'target_amount_max')::numeric,
    p_set ->> 'score_measure',
    p_set ->> 'distance_unit'
  from generate_series(0, p_count - 1) as g(i);
end;
$function$;


drop function public.ai_import_exercise_sets(jsonb);

create function public.ai_import_exercise_sets(p_exercise jsonb)
returns table (
  set_position integer,
  target_reps integer,
  target_reps_max integer,
  weight_mode text,
  percentage numeric,
  percentage_max numeric,
  absolute_weight_kg numeric,
  rpe_min numeric,
  rpe_max numeric,
  basis_exercise_id uuid,
  note text,
  measure text,
  target_amount numeric,
  target_amount_max numeric,
  score_measure text,
  distance_unit text
)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_set jsonb;
  v_count integer;
  v_next integer := 0;
  v_unreadable text;
begin
  for v_set in
    select s.value
    from jsonb_array_elements(coalesce(p_exercise -> 'sets', '[]'::jsonb))
      with ordinality s(value, n)
    order by s.n
  loop
    v_count := coalesce((v_set ->> 'sets')::integer, 1);
    -- The same bound the extraction flow applies.
    if v_count not between 1 and 50 then
      raise exception 'invalid_input: a set count must be between 1 and 50'
        using errcode = 'P0001';
    end if;

    -- No measure is reps, as in every result before schema 3. The set
    -- constraints refuse anything else that's wrong (an unknown measure, a
    -- score equal to the measure, an amount out of bounds).
    measure := coalesce(nullif(v_set ->> 'measure', ''), 'reps');
    if measure = 'reps' then
      target_reps := (v_set ->> 'reps')::integer;
      target_reps_max := (v_set ->> 'repsMax')::integer;
      target_amount := null;
      target_amount_max := null;
    else
      target_reps := null;
      target_reps_max := null;
      target_amount := (v_set ->> 'amount')::numeric;
      target_amount_max := (v_set ->> 'amountMax')::numeric;
    end if;
    score_measure := nullif(v_set ->> 'score', '');
    -- The system the distance was printed in (miles, yards: imperial), so the
    -- set reads as written. Absent before it was recorded: null, which
    -- follows the exercise, then the lifter.
    distance_unit := case when measure = 'distance' then nullif(v_set ->> 'distanceUnit', '') end;
    percentage := (v_set ->> 'percent')::numeric;
    percentage_max := (v_set ->> 'percentMax')::numeric;
    rpe_min := (v_set ->> 'rpeMin')::numeric;
    rpe_max := (v_set ->> 'rpeMax')::numeric;
    basis_exercise_id := null;

    if percentage is not null then
      weight_mode := 'percentage';
      absolute_weight_kg := null;
      if jsonb_typeof(v_set -> 'basisExercise') = 'object' then
        basis_exercise_id := public.ai_import_resolve_exercise(
          v_set -> 'basisExercise' ->> 'name',
          v_set -> 'basisExercise' -> 'match'
        );
      end if;
    elsif (v_set ->> 'noLoad')::boolean is true then
      -- Takes no load at all: an erg, a run, a plank (#218).
      weight_mode := 'none';
      absolute_weight_kg := null;
    elsif (v_set ->> 'openLoad')::boolean is true then
      -- No load prescribed: the lifter picks the weight on the day (#66).
      weight_mode := 'open';
      absolute_weight_kg := null;
    else
      -- Left null when absent, for the weight_mode_value constraint to refuse.
      weight_mode := 'absolute';
      absolute_weight_kg := (v_set ->> 'weightKg')::numeric;
    end if;

    select string_agg(u.value, ', ') into v_unreadable
    from jsonb_array_elements_text(coalesce(v_set -> 'unreadable', '[]'::jsonb)) u(value);
    note := nullif(concat_ws(
      '. ',
      nullif(trim(v_set ->> 'note'), ''),
      'Could not read: ' || v_unreadable
    ), '');

    for i in 1..v_count loop
      set_position := v_next;
      v_next := v_next + 1;
      return next;
    end loop;
  end loop;
end;
$$;

revoke all on function public.ai_import_exercise_sets(jsonb) from public, anon;
grant execute on function public.ai_import_exercise_sets(jsonb) to authenticated;

create or replace function public.ai_import_create_workout(
  p_reviewed jsonb,
  p_today date
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_weeks jsonb := coalesce(p_reviewed -> 'weeks', '[]'::jsonb);
  v_day jsonb := coalesce(v_weeks -> 0 -> 'days' -> 0, '{}'::jsonb);
  v_placed jsonb := public.ai_import_place_notes(p_reviewed);
  v_workout_id uuid;
  v_exercise jsonb;
  v_index integer;
  v_workout_exercise_id uuid;
begin
  -- Building only the first day would silently drop the others.
  if jsonb_array_length(v_weeks) > 1
    or jsonb_array_length(coalesce(v_weeks -> 0 -> 'days', '[]'::jsonb)) > 1 then
    raise exception 'invalid_input: a workout has exactly one day' using errcode = 'P0001';
  end if;

  insert into public.workouts (
    user_id, title, date, notes, is_public, is_copy, is_imported
  ) values (
    v_user_id,
    coalesce(
      nullif(trim(p_reviewed ->> 'title'), ''),
      nullif(trim(v_day ->> 'title'), ''),
      'Imported workout'
    ),
    p_today,
    -- The import's description leads, as its own paragraph.
    nullif(concat_ws(
      E'\n\n',
      nullif(trim(p_reviewed ->> 'description'), ''),
      nullif(concat_ws(
        E'\n', nullif(trim(v_day ->> 'notes'), ''), v_placed ->> '0.0', v_placed ->> '0', v_placed ->> ''
      ), '')
    ), ''),
    false, true, true
  )
  returning id into v_workout_id;

  for v_exercise, v_index in
    select e.value, (e.n - 1)::integer
    from jsonb_array_elements(public.ai_import_day_exercises(v_day))
      with ordinality e(value, n)
    order by e.n
  loop
    insert into public.workout_exercises (workout_id, user_id, exercise_id, position, notes)
    values (
      v_workout_id,
      v_user_id,
      public.ai_import_resolve_exercise(v_exercise ->> 'name', v_exercise -> 'match'),
      v_index,
      nullif(concat_ws(
        E'\n', nullif(trim(v_exercise ->> 'notes'), ''), v_placed ->> ('0.0.' || v_index)
      ), '')
    )
    returning id into v_workout_exercise_id;

    insert into public.workout_sets (
      workout_exercise_id, user_id, position, target_reps, target_reps_max,
      weight_mode, percentage, percentage_max, absolute_weight_kg,
      rpe_min, rpe_max, basis_exercise_id, note,
      measure, target_amount, target_amount_max, score_measure, distance_unit
    )
    select
      v_workout_exercise_id, v_user_id, s.set_position, s.target_reps, s.target_reps_max,
      s.weight_mode, s.percentage, s.percentage_max, s.absolute_weight_kg,
      s.rpe_min, s.rpe_max, s.basis_exercise_id, s.note,
      s.measure, s.target_amount, s.target_amount_max, s.score_measure, s.distance_unit
    from public.ai_import_exercise_sets(v_exercise) s;
  end loop;

  return v_workout_id;
end;
$$;


create or replace function public.ai_import_create_program(p_reviewed jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_placed jsonb := public.ai_import_place_notes(p_reviewed);
  v_program_id uuid;
  v_week jsonb;
  v_week_index integer;
  v_program_week_id uuid;
  v_day jsonb;
  v_day_index integer;
  v_position integer := 0;
  v_program_day_id uuid;
  v_has_exercises boolean;
  v_session jsonb;
  v_session_index integer;
  v_program_session_id uuid;
  v_exercise jsonb;
  v_exercise_index integer;
  v_flat_index integer;
  v_program_exercise_id uuid;
begin
  insert into public.programs (
    user_id, name, description, is_public, is_copy, is_imported
  ) values (
    v_user_id,
    coalesce(nullif(trim(p_reviewed ->> 'title'), ''), 'Imported program'),
    -- The import's description, then any content that couldn't be placed
    -- on a week, day or exercise, which was the whole description before.
    nullif(concat_ws(E'\n\n', nullif(trim(p_reviewed ->> 'description'), ''), v_placed ->> ''), ''),
    false, true, true
  )
  returning id into v_program_id;

  for v_week, v_week_index in
    select w.value, (w.n - 1)::integer
    from jsonb_array_elements(coalesce(p_reviewed -> 'weeks', '[]'::jsonb))
      with ordinality w(value, n)
    order by w.n
  loop
    insert into public.program_weeks (
      program_id, user_id, week_number, label, notes, position
    ) values (
      v_program_id,
      v_user_id,
      v_week_index + 1,
      nullif(trim(v_week ->> 'label'), ''),
      v_placed ->> v_week_index::text,
      v_week_index
    )
    returning id into v_program_week_id;

    for v_day, v_day_index in
      select d.value, (d.n - 1)::integer
      from jsonb_array_elements(coalesce(v_week -> 'days', '[]'::jsonb))
        with ordinality d(value, n)
      order by d.n
    loop
      v_has_exercises := jsonb_array_length(public.ai_import_day_exercises(v_day)) > 0;

      insert into public.program_days (
        program_id, program_week_id, user_id, day_number, title, is_rest_day, notes, position
      ) values (
        v_program_id,
        v_program_week_id,
        v_user_id,
        v_day_index + 1,
        coalesce(
          nullif(trim(v_day ->> 'title'), ''),
          initcap(nullif(trim(v_day ->> 'weekday'), '')),
          case when (v_day ->> 'isRestDay')::boolean then 'Rest day'
               else 'Day ' || (v_day_index + 1) end
        ),
        -- start_program skips a rest day's exercises, so this can't be set on
        -- a day that has any.
        coalesce((v_day ->> 'isRestDay')::boolean, false) and not v_has_exercises,
        nullif(concat_ws(
          E'\n',
          nullif(trim(v_day ->> 'notes'), ''),
          v_placed ->> (v_week_index || '.' || v_day_index)
        ), ''),
        v_position
      )
      returning id into v_program_day_id;
      v_position := v_position + 1;
      v_flat_index := 0;

      for v_session, v_session_index in
        select s.value, (s.n - 1)::integer
        from jsonb_array_elements(public.ai_import_day_sessions(v_day)) with ordinality s(value, n)
        order by s.n
      loop
        insert into public.program_sessions (program_day_id, user_id, title, notes, position)
        values (
          v_program_day_id,
          v_user_id,
          nullif(trim(v_session ->> 'title'), ''),
          nullif(trim(v_session ->> 'notes'), ''),
          v_session_index
        )
        returning id into v_program_session_id;

        for v_exercise, v_exercise_index in
          select e.value, (e.n - 1)::integer
          from jsonb_array_elements(coalesce(v_session -> 'exercises', '[]'::jsonb))
            with ordinality e(value, n)
          order by e.n
        loop
          insert into public.program_exercises (
            program_day_id, program_session_id, user_id, exercise_id, position, notes
          ) values (
            v_program_day_id,
            v_program_session_id,
            v_user_id,
            public.ai_import_resolve_exercise(v_exercise ->> 'name', v_exercise -> 'match'),
            v_exercise_index,
            nullif(concat_ws(
              E'\n',
              nullif(trim(v_exercise ->> 'notes'), ''),
              v_placed ->> (v_week_index || '.' || v_day_index || '.' || v_flat_index)
            ), '')
          )
          returning id into v_program_exercise_id;
          v_flat_index := v_flat_index + 1;

          insert into public.program_sets (
            program_exercise_id, user_id, position, target_reps, target_reps_max,
            weight_mode, percentage, percentage_max, absolute_weight_kg,
            rpe_min, rpe_max, basis_exercise_id, note,
            measure, target_amount, target_amount_max, score_measure, distance_unit
          )
          select
            v_program_exercise_id, v_user_id, s.set_position, s.target_reps, s.target_reps_max,
            s.weight_mode, s.percentage, s.percentage_max, s.absolute_weight_kg,
            s.rpe_min, s.rpe_max, s.basis_exercise_id, s.note,
            s.measure, s.target_amount, s.target_amount_max, s.score_measure, s.distance_unit
          from public.ai_import_exercise_sets(v_exercise) s;
        end loop;
      end loop;
    end loop;
  end loop;

  return v_program_id;
end;
$$;
