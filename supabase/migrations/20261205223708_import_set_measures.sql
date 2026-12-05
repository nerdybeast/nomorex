-- AI import reads sets measured by time, distance or calories (#215, stage
-- 6 #220). A reviewed set may carry `measure` ('time', 'distance' or
-- 'calories'), `amount` and `amountMax` in seconds, meters or calories,
-- `score`, and `noLoad` (an erg, a run, a plank: weight_mode 'none'). See
-- supabase/functions/ai/ai_import/normalize.ts, import schema 3.
--
-- ai_import_exercise_sets returns four more columns, so it's dropped and
-- created again; ai_import_create_workout and ai_import_create_program are
-- redefined from their newest definitions in
-- 20261123052813_import_description.sql to insert them. Nothing else in them
-- changed. Results stored before schema 3 carry none of these keys and save
-- as reps sets, as before.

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
  score_measure text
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
      measure, target_amount, target_amount_max, score_measure
    )
    select
      v_workout_exercise_id, v_user_id, s.set_position, s.target_reps, s.target_reps_max,
      s.weight_mode, s.percentage, s.percentage_max, s.absolute_weight_kg,
      s.rpe_min, s.rpe_max, s.basis_exercise_id, s.note,
      s.measure, s.target_amount, s.target_amount_max, s.score_measure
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
            measure, target_amount, target_amount_max, score_measure
          )
          select
            v_program_exercise_id, v_user_id, s.set_position, s.target_reps, s.target_reps_max,
            s.weight_mode, s.percentage, s.percentage_max, s.absolute_weight_kg,
            s.rpe_min, s.rpe_max, s.basis_exercise_id, s.note,
            s.measure, s.target_amount, s.target_amount_max, s.score_measure
          from public.ai_import_exercise_sets(v_exercise) s;
        end loop;
      end loop;
    end loop;
  end loop;

  return v_program_id;
end;
$$;
