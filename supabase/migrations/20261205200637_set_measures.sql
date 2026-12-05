-- Sets measured by time, distance or calories (#215, stage 1 #221).
--
-- A set used to be reps × load. It's now a measure × an optional load:
--   measure            'reps' (default), 'time', 'distance' or 'calories'.
--                      Reps keep using target_reps / target_reps_max; the other
--                      measures use target_amount / target_amount_max, stored
--                      in seconds, meters or calories. Only the app converts.
--   score_measure      optional second metric the lifter records as the
--                      outcome ("500 m for time"); never the same as measure.
--   weight_mode 'none' no load at all (Assault Bike, Plank). 'open' still means
--                      "the lifter picks a load on the day".
-- Prescription columns are generic because every copy RPC carries them; the
-- logged results are typed (actual_duration_s, actual_distance_m,
-- actual_calories) because logging columns are never copied, and a set can
-- then hold its prescribed result and its score at once.
--
-- Exercises get defaults that preselect the Add sets sheet, and a distance
-- unit that overrides the lifter's (ergs show meters everywhere). Profiles get
-- the lifter's own distance unit, separate from kg/lbs.
--
-- Every existing row reads as measure = 'reps' and behaves as before.

-- ---------------------------------------------------------------------------
-- Prescription: program_sets and workout_sets
-- ---------------------------------------------------------------------------

alter table public.program_sets
  add column measure text not null default 'reps',
  add column target_amount numeric,
  add column target_amount_max numeric,
  add column score_measure text;

alter table public.workout_sets
  add column measure text not null default 'reps',
  add column target_amount numeric,
  add column target_amount_max numeric,
  add column score_measure text,
  add column actual_duration_s numeric,
  add column actual_distance_m numeric,
  add column actual_calories numeric;

-- Bounds match what the steppers will allow: time 1 s to 24 h, distance above
-- 0 up to 1,000 km, calories 1 to 10,000. A range's top is at or above its
-- bottom, as for reps and %1RM. A reps set has no amount, and a non-reps set
-- has no target reps, so each value has one meaning.
alter table public.program_sets
  add constraint program_sets_measure_check
    check (measure in ('reps', 'time', 'distance', 'calories')),
  add constraint program_sets_score_measure_check check (
    score_measure is null
    or (score_measure in ('reps', 'time', 'distance', 'calories') and score_measure <> measure)
  ),
  add constraint program_sets_measure_amount check (
    (measure = 'reps' and target_amount is null and target_amount_max is null)
    or (measure <> 'reps' and target_amount is not null
        and target_reps is null and target_reps_max is null)
  ),
  add constraint program_sets_amount_bounds check (
    target_amount is null
    or (measure = 'time' and target_amount >= 1 and target_amount <= 86400)
    or (measure = 'distance' and target_amount > 0 and target_amount <= 1000000)
    or (measure = 'calories' and target_amount >= 1 and target_amount <= 10000)
  ),
  add constraint program_sets_amount_range check (
    target_amount_max is null
    or (
      target_amount_max >= target_amount
      and (
        (measure = 'time' and target_amount_max <= 86400)
        or (measure = 'distance' and target_amount_max <= 1000000)
        or (measure = 'calories' and target_amount_max <= 10000)
      )
    )
  );

alter table public.workout_sets
  add constraint workout_sets_measure_check
    check (measure in ('reps', 'time', 'distance', 'calories')),
  add constraint workout_sets_score_measure_check check (
    score_measure is null
    or (score_measure in ('reps', 'time', 'distance', 'calories') and score_measure <> measure)
  ),
  add constraint workout_sets_measure_amount check (
    (measure = 'reps' and target_amount is null and target_amount_max is null)
    or (measure <> 'reps' and target_amount is not null
        and target_reps is null and target_reps_max is null)
  ),
  add constraint workout_sets_amount_bounds check (
    target_amount is null
    or (measure = 'time' and target_amount >= 1 and target_amount <= 86400)
    or (measure = 'distance' and target_amount > 0 and target_amount <= 1000000)
    or (measure = 'calories' and target_amount >= 1 and target_amount <= 10000)
  ),
  add constraint workout_sets_amount_range check (
    target_amount_max is null
    or (
      target_amount_max >= target_amount
      and (
        (measure = 'time' and target_amount_max <= 86400)
        or (measure = 'distance' and target_amount_max <= 1000000)
        or (measure = 'calories' and target_amount_max <= 10000)
      )
    )
  ),
  add constraint workout_sets_actual_measures_nonnegative check (
    (actual_duration_s is null or actual_duration_s >= 0)
    and (actual_distance_m is null or actual_distance_m >= 0)
    and (actual_calories is null or actual_calories >= 0)
  );

-- weight_mode gains 'none': no load at all, so both load columns stay null.
alter table public.program_sets
  drop constraint program_sets_weight_mode_check,
  drop constraint program_sets_weight_mode_value;

alter table public.program_sets
  add constraint program_sets_weight_mode_check
    check (weight_mode in ('percentage', 'absolute', 'open', 'none')),
  add constraint program_sets_weight_mode_value check (
    (weight_mode = 'percentage' and percentage is not null)
    or (weight_mode = 'absolute' and absolute_weight_kg is not null)
    or (weight_mode in ('open', 'none') and percentage is null and absolute_weight_kg is null)
  );

alter table public.workout_sets
  drop constraint workout_sets_weight_mode_check,
  drop constraint workout_sets_weight_mode_value;

alter table public.workout_sets
  add constraint workout_sets_weight_mode_check
    check (weight_mode in ('percentage', 'absolute', 'open', 'none')),
  add constraint workout_sets_weight_mode_value check (
    (weight_mode = 'percentage' and percentage is not null)
    or (weight_mode = 'absolute' and absolute_weight_kg is not null)
    or (weight_mode in ('open', 'none') and percentage is null and absolute_weight_kg is null)
  );

-- ---------------------------------------------------------------------------
-- Exercises: defaults for the Add sets sheet, and a distance unit override
-- ---------------------------------------------------------------------------

-- All nullable: null means "no default" (reps × weight) and, for
-- distance_unit, "follow the lifter's preference". Allowed on custom rows too,
-- so a lifter can set them on their own exercises.
alter table public.exercises
  add column default_measure text,
  add column default_score_measure text,
  add column default_load text,
  add column distance_unit text;

alter table public.exercises
  add constraint exercises_default_measure_check
    check (default_measure is null or default_measure in ('reps', 'time', 'distance', 'calories')),
  add constraint exercises_default_score_measure_check check (
    default_score_measure is null
    or (
      default_score_measure in ('reps', 'time', 'distance', 'calories')
      and default_score_measure is distinct from coalesce(default_measure, 'reps')
    )
  ),
  add constraint exercises_default_load_check
    check (default_load is null or default_load in ('weighted', 'bodyweight', 'none')),
  add constraint exercises_distance_unit_check
    check (distance_unit is null or distance_unit in ('metric', 'imperial'));

-- ---------------------------------------------------------------------------
-- Profiles: the lifter's distance unit, separate from kg/lbs
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column distance_unit text not null default 'metric',
  add constraint profiles_distance_unit_check check (distance_unit in ('metric', 'imperial'));

-- ---------------------------------------------------------------------------
-- Functions that copy, rewrite or finish sets carry the new columns.
-- Each starts from its newest definition:
--   copy_workout_tree, copy_workout, replace_program_set_group
--                                    20261116015735_add_set_type.sql
--   replace_workout_set_group        20261116034616_add_replace_workout_set_group.sql
--   _copy_program_session_contents, copy_program, start_program
--                                    20261122042254_program_day_sessions.sql
--   finish_workout                   20261203052248_workout_set_basis_one_rep_max.sql
-- duplicate_workout / repeat_workout / finish_workout's next instance go
-- through new_workout_from -> copy_workout_tree; duplicate_program_week,
-- copy_program_day and duplicate_program_session go through
-- _copy_program_day_contents -> _copy_program_session_contents. The logged
-- actual_* columns are never copied.
-- ---------------------------------------------------------------------------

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
    measure, target_amount, target_amount_max, score_measure
  )
  select
    se.new_id, v_user_id, ws.position, ws.target_reps, ws.target_reps_max,
    ws.weight_mode, ws.percentage, ws.percentage_max, ws.absolute_weight_kg,
    ws.rpe_min, ws.rpe_max, ws.basis_exercise_id, ws.note, ws.set_type,
    ws.measure, ws.target_amount, ws.target_amount_max, ws.score_measure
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
    measure, target_amount, target_amount_max, score_measure
  )
  select
    se.new_id, v_user_id, ws.position, ws.target_reps, ws.target_reps_max,
    ws.weight_mode, ws.percentage, ws.percentage_max, ws.absolute_weight_kg,
    ws.rpe_min, ws.rpe_max,
    (v_map ->> ws.basis_exercise_id::text)::uuid, ws.note, ws.set_type,
    ws.measure, ws.target_amount, ws.target_amount_max, ws.score_measure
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
    measure, target_amount, target_amount_max, score_measure
  )
  select
    ex.new_id, p_user_id, ps.position, ps.target_reps, ps.target_reps_max,
    ps.weight_mode, ps.percentage, ps.percentage_max, ps.absolute_weight_kg,
    ps.rpe_min, ps.rpe_max, ps.basis_exercise_id, ps.note, ps.set_type,
    ps.measure, ps.target_amount, ps.target_amount_max, ps.score_measure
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
    measure, target_amount, target_amount_max, score_measure
  )
  select
    ex.new_id, v_user_id, ps.position, ps.target_reps, ps.target_reps_max,
    ps.weight_mode, ps.percentage, ps.percentage_max, ps.absolute_weight_kg,
    ps.rpe_min, ps.rpe_max,
    (v_map ->> ps.basis_exercise_id::text)::uuid, ps.note, ps.set_type,
    ps.measure, ps.target_amount, ps.target_amount_max, ps.score_measure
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
              measure, target_amount, target_amount_max, score_measure
            ) values (
              v_workout_exercise_id, v_user_id, v_set.position, v_set.target_reps,
              v_set.target_reps_max, v_set.weight_mode, v_set.percentage,
              v_set.percentage_max, v_set.absolute_weight_kg,
              v_set.rpe_min, v_set.rpe_max, v_set.basis_exercise_id, v_set.note,
              v_set.set_type, v_set.measure, v_set.target_amount,
              v_set.target_amount_max, v_set.score_measure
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
    measure, target_amount, target_amount_max, score_measure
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
    p_set ->> 'score_measure'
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
    measure, target_amount, target_amount_max, score_measure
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
    p_set ->> 'score_measure'
  from generate_series(0, p_count - 1) as g(i);
end;
$function$;

CREATE OR REPLACE FUNCTION public.finish_workout(p_workout_id uuid, p_session_notes text, p_today date, p_resolved jsonb DEFAULT '[]'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$;
