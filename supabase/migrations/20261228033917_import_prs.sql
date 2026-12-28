-- #251: importing PRs from photos and PDFs. A third import type, 'prs', beside
-- 'workout' and 'program', on both paths (hosted and the lifter's own key).
-- Its result is a list of lifts with a weight, reps and a date rather than
-- weeks of sessions, and accepting it saves one personal_bests row per lift
-- the lifter kept.
alter table public.ai_import_jobs
  drop constraint ai_import_jobs_requested_type_check,
  add constraint ai_import_jobs_requested_type_check
    check (requested_type in ('workout', 'program', 'prs')),
  drop constraint ai_import_jobs_detected_type_check,
  add constraint ai_import_jobs_detected_type_check
    check (detected_type in ('workout', 'program', 'prs')),
  -- How many PRs an accepted 'prs' import saved. They're many rows, so
  -- there's no single item to point at as for a workout or program.
  add column accepted_pr_count integer check (accepted_pr_count > 0),
  drop constraint ai_import_jobs_one_accepted_item,
  add constraint ai_import_jobs_one_accepted_item
    check (num_nonnulls(accepted_workout_id, accepted_program_id, accepted_pr_count) <= 1);

-- ---------------------------------------------------------------------------
-- The functions that check a type. Bodies unchanged from
-- 20261215022636_own_key_import_run_window.sql (ai_import_start) and
-- 20261129200544_import_history.sql (the rest) apart from 'prs'.
-- ---------------------------------------------------------------------------

create or replace function public.ai_import_start(
  p_import_id uuid,
  p_requested_type text default null,
  p_source jsonb default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_check jsonb;
  v_previous public.ai_import_jobs%rowtype;
  v_job_id uuid;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if p_import_id is null then
    raise exception 'invalid_input: an import id is required' using errcode = 'P0001';
  end if;
  if p_requested_type is not null and p_requested_type not in ('workout', 'program', 'prs') then
    raise exception 'invalid_input: unknown import type' using errcode = 'P0001';
  end if;
  if not public.ai_import_valid_source(p_source) then
    raise exception 'invalid_input: unknown file summary' using errcode = 'P0001';
  end if;

  -- Serializes one user's starts, so the caps below are counted and consumed
  -- as a single step.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('ai_import:' || v_user_id::text, 0)
  );

  update public.ai_import_jobs j
  set status = 'failed',
      failure_code = 'abandoned',
      counts_toward_limits = false,
      finished_at = now()
  from public.ai_import_limits l
  where j.user_id = v_user_id
    and j.status = 'processing'
    and public.ai_import_run_deadline(j.provider, j.started_at, l.max_job_seconds) < now();

  v_check := public.ai_import_check();
  if not (v_check ->> 'allowed')::boolean then
    raise exception '%: this import cannot start', v_check ->> 'reason'
      using errcode = 'P0001';
  end if;

  select * into v_previous
  from public.ai_import_jobs j
  where j.user_id = v_user_id
    and j.import_id = p_import_id
    and j.status <> 'replaced'
  for update;

  if found then
    if v_previous.status not in ('ready', 'failed', 'cancelled') then
      raise exception 'import_closed: import % can no longer be run', p_import_id
        using errcode = 'P0001';
    end if;
    update public.ai_import_jobs set status = 'replaced' where id = v_previous.id;
    delete from public.ai_import_results where job_id = v_previous.id;
  end if;

  insert into public.ai_import_jobs (user_id, import_id, requested_type, source)
  values (v_user_id, p_import_id, p_requested_type, coalesce(p_source, v_previous.source))
  returning id into v_job_id;

  return v_job_id;
end;
$$;

create or replace function public.ai_import_finish(
  p_job_id uuid,
  p_detected_type text default null,
  p_result jsonb default null,
  p_failure_code text default null,
  p_input_tokens integer default null,
  p_output_tokens integer default null,
  p_model text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_job public.ai_import_jobs%rowtype;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if (p_result is null) = (p_failure_code is null) then
    raise exception 'invalid_input: give either a result or a failure code'
      using errcode = 'P0001';
  end if;
  if p_result is not null and coalesce(p_detected_type, '') not in ('workout', 'program', 'prs') then
    raise exception 'invalid_input: a result needs a detected type' using errcode = 'P0001';
  end if;
  -- 'abandoned' is only ever assigned by the database.
  if p_failure_code = 'abandoned' then
    raise exception 'invalid_input: unknown failure code' using errcode = 'P0001';
  end if;
  -- Far above real output (about 100 KB at the 20,000 token cap). Callers run
  -- as the user, so this stops a modified client storing arbitrary amounts.
  if pg_catalog.octet_length(p_result::text) > 1048576 then
    raise exception 'result_too_large: the result exceeds 1 MiB' using errcode = 'P0001';
  end if;

  select * into v_job
  from public.ai_import_jobs j
  where j.id = p_job_id and j.user_id = v_user_id
  for update;
  if not found then
    raise exception 'not_found: import job % is not available', p_job_id
      using errcode = 'P0001';
  end if;
  if v_job.status = 'cancelled' then
    -- Record what the call cost, nothing else.
    update public.ai_import_jobs
    set input_tokens = p_input_tokens, output_tokens = p_output_tokens, model = p_model
    where id = p_job_id;
    return;
  end if;
  if v_job.status <> 'processing' then
    raise exception 'not_processing: import job % already finished', p_job_id
      using errcode = 'P0001';
  end if;

  update public.ai_import_jobs
  set status = case when p_result is null then 'failed' else 'ready' end,
      detected_type = p_detected_type,
      failure_code = p_failure_code,
      -- A fully processed file with no workout in it still used an import.
      counts_toward_limits = p_result is not null or p_failure_code = 'no_workout_found',
      finished_at = now(),
      input_tokens = p_input_tokens,
      output_tokens = p_output_tokens,
      model = p_model
  where id = p_job_id;

  if p_result is not null then
    insert into public.ai_import_results (job_id, user_id, payload)
    values (p_job_id, v_user_id, p_result);
  end if;
end;
$$;

create or replace function public.ai_import_begin(
  p_import_id uuid,
  p_provider text,
  p_requested_type text default null,
  p_source jsonb default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_max_open constant integer := 20;
  v_previous public.ai_import_jobs%rowtype;
  v_job_id uuid;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if p_import_id is null then
    raise exception 'invalid_input: an import id is required' using errcode = 'P0001';
  end if;
  if coalesce(p_provider, '') not in ('anthropic', 'openai', 'gemini', 'on_device') then
    raise exception 'invalid_input: not a provider the app can run' using errcode = 'P0001';
  end if;
  if p_requested_type is not null and p_requested_type not in ('workout', 'program', 'prs') then
    raise exception 'invalid_input: unknown import type' using errcode = 'P0001';
  end if;
  if not public.ai_import_valid_source(p_source) then
    raise exception 'invalid_input: unknown file summary' using errcode = 'P0001';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('ai_import:' || v_user_id::text, 0)
  );

  select * into v_previous
  from public.ai_import_jobs j
  where j.user_id = v_user_id
    and j.import_id = p_import_id
    and j.status <> 'replaced'
  for update;

  if found then
    if not (v_previous.status in ('ready', 'failed', 'cancelled')
            or (v_previous.status = 'processing' and v_previous.provider <> 'hosted')) then
      raise exception 'import_closed: import % can no longer be run', p_import_id
        using errcode = 'P0001';
    end if;
    update public.ai_import_jobs set status = 'replaced' where id = v_previous.id;
    delete from public.ai_import_results where job_id = v_previous.id;
  end if;

  if (select count(*) from public.ai_import_jobs j
      where j.user_id = v_user_id and j.status in ('ready', 'processing')
        and j.provider <> 'hosted') >= v_max_open then
    raise exception 'too_many_pending: review or discard an import first'
      using errcode = 'P0001';
  end if;

  insert into public.ai_import_jobs (
    user_id, import_id, status, provider, requested_type, counts_toward_limits, source
  ) values (
    v_user_id, p_import_id, 'processing', p_provider, p_requested_type, false,
    coalesce(p_source, v_previous.source)
  )
  returning id into v_job_id;

  return v_job_id;
end;
$$;

create or replace function public.ai_import_save_result(
  p_import_id uuid,
  p_detected_type text,
  p_result jsonb,
  p_provider text,
  p_requested_type text default null,
  p_model text default null,
  p_input_tokens integer default null,
  p_output_tokens integer default null,
  p_job_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_max_ready constant integer := 20;
  v_previous public.ai_import_jobs%rowtype;
  v_job public.ai_import_jobs%rowtype;
  v_job_id uuid;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if p_import_id is null then
    raise exception 'invalid_input: an import id is required' using errcode = 'P0001';
  end if;
  -- Hosted runs are started and finished by the ai function, which is the only
  -- place their caps are enforced.
  if coalesce(p_provider, '') not in ('anthropic', 'openai', 'gemini', 'on_device') then
    raise exception 'invalid_input: not a provider the app can save for' using errcode = 'P0001';
  end if;
  if coalesce(p_detected_type, '') not in ('workout', 'program', 'prs') then
    raise exception 'invalid_input: a result needs a detected type' using errcode = 'P0001';
  end if;
  if p_requested_type is not null and p_requested_type not in ('workout', 'program', 'prs') then
    raise exception 'invalid_input: unknown import type' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_result) is distinct from 'object' then
    raise exception 'invalid_input: the result must be an object' using errcode = 'P0001';
  end if;
  -- Same ceiling as ai_import_finish.
  if pg_catalog.octet_length(p_result::text) > 1048576 then
    raise exception 'result_too_large: the result exceeds 1 MiB' using errcode = 'P0001';
  end if;

  -- The same per-user lock as ai_import_start, so a save and a hosted start
  -- for one import can't both take it.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('ai_import:' || v_user_id::text, 0)
  );

  if p_job_id is not null then
    select * into v_job
    from public.ai_import_jobs j
    where j.id = p_job_id and j.user_id = v_user_id and j.import_id = p_import_id
    for update;
    if not found or v_job.provider = 'hosted' then
      raise exception 'not_found: import job % is not available', p_job_id
        using errcode = 'P0001';
    end if;
    if v_job.status <> 'processing' then
      raise exception 'not_processing: import job % already finished', p_job_id
        using errcode = 'P0001';
    end if;

    update public.ai_import_jobs
    set status = 'ready',
        provider = p_provider,
        requested_type = p_requested_type,
        detected_type = p_detected_type,
        finished_at = now(),
        input_tokens = p_input_tokens,
        output_tokens = p_output_tokens,
        model = p_model
    where id = p_job_id;

    insert into public.ai_import_results (job_id, user_id, payload)
    values (p_job_id, v_user_id, p_result);
    return p_job_id;
  end if;

  select * into v_previous
  from public.ai_import_jobs j
  where j.user_id = v_user_id
    and j.import_id = p_import_id
    and j.status <> 'replaced'
  for update;

  if found then
    if v_previous.status not in ('ready', 'failed', 'cancelled') then
      raise exception 'import_closed: import % can no longer be run', p_import_id
        using errcode = 'P0001';
    end if;
    update public.ai_import_jobs set status = 'replaced' where id = v_previous.id;
    delete from public.ai_import_results where job_id = v_previous.id;
  end if;

  if (select count(*) from public.ai_import_jobs j
      where j.user_id = v_user_id and j.status = 'ready') >= v_max_ready then
    raise exception 'too_many_pending: review or discard an import first'
      using errcode = 'P0001';
  end if;

  insert into public.ai_import_jobs (
    user_id, import_id, status, provider, requested_type, detected_type,
    counts_toward_limits, finished_at, input_tokens, output_tokens, model, source
  ) values (
    v_user_id, p_import_id, 'ready', p_provider, p_requested_type, p_detected_type,
    false, now(), p_input_tokens, p_output_tokens, p_model, v_previous.source
  )
  returning id into v_job_id;

  insert into public.ai_import_results (job_id, user_id, payload)
  values (v_job_id, v_user_id, p_result);

  return v_job_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Accept
-- ---------------------------------------------------------------------------

-- Body unchanged from 20261109043825_add_ai_import_foundation.sql apart from
-- pr_count.
create or replace function public.ai_import_claim(p_job_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_job public.ai_import_jobs%rowtype;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;

  select * into v_job
  from public.ai_import_jobs j
  where j.id = p_job_id and j.user_id = v_user_id
  for update;
  if not found then
    raise exception 'not_found: import job % is not available', p_job_id
      using errcode = 'P0001';
  end if;
  if v_job.status not in ('ready', 'accepted') then
    raise exception 'not_ready: import job % cannot be accepted', p_job_id
      using errcode = 'P0001';
  end if;

  return jsonb_build_object(
    'status', v_job.status,
    'workout_id', v_job.accepted_workout_id,
    'program_id', v_job.accepted_program_id,
    'pr_count', v_job.accepted_pr_count
  );
end;
$$;

-- ai_import_mark_accepted's counterpart for PRs. Security definer because
-- users can't write job rows; it only ever closes the caller's own ready
-- 'prs' job.
create function public.ai_import_mark_prs_accepted(p_job_id uuid, p_count integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if p_count is null or p_count < 1 then
    raise exception 'invalid_input: no PRs were saved' using errcode = 'P0001';
  end if;

  update public.ai_import_jobs
  set status = 'accepted', accepted_pr_count = p_count
  where id = p_job_id and user_id = v_user_id and status = 'ready'
    and coalesce(requested_type, detected_type) = 'prs';
  if not found then
    raise exception 'not_ready: import job % cannot be accepted', p_job_id
      using errcode = 'P0001';
  end if;

  delete from public.ai_import_results where job_id = p_job_id;
end;
$$;

-- Saves the PRs the lifter kept and returns how many. Each of
-- p_reviewed.prs is { name, match, weightKg, reps?, date?, note?,
-- useAsCurrentMax? }; one without a date was lifted p_today.
--
-- The current max: a lift that has none gets one from its newest imported PR.
-- A lift that has one keeps it, unless a PR says useAsCurrentMax, which makes
-- that PR the current max from p_today. The 10 reps are the app's
-- kMaxEstimableReps: an entry past it can't be anyone's current max.
create function public.ai_import_create_prs(p_reviewed jsonb, p_today date)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_pr jsonb;
  v_rows jsonb := '[]'::jsonb;
  v_count integer;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;
  if p_today is null then
    raise exception 'invalid_input: a date is required' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_reviewed -> 'prs') is distinct from 'array'
     or jsonb_array_length(p_reviewed -> 'prs') = 0 then
    raise exception 'invalid_input: there are no PRs to save' using errcode = 'P0001';
  end if;

  -- One at a time, so a new custom exercise named twice is created once.
  for v_pr in select value from jsonb_array_elements(p_reviewed -> 'prs') loop
    -- A weight still in the file's unit must not be saved as kg.
    if jsonb_typeof(v_pr -> 'weightKg') is distinct from 'number' then
      raise exception 'invalid_input: a PR needs a weight in kg' using errcode = 'P0001';
    end if;
    v_rows := v_rows || jsonb_build_array(v_pr || jsonb_build_object(
      'savedExerciseId', public.ai_import_resolve_exercise(v_pr ->> 'name', v_pr -> 'match')
    ));
  end loop;

  with prs as (
    select
      (value ->> 'savedExerciseId')::uuid as exercise_id,
      (value ->> 'weightKg')::numeric as weight_kg,
      coalesce((value ->> 'reps')::integer, 1) as reps,
      coalesce((value ->> 'date')::date, p_today) as lifted_on,
      nullif(btrim(value ->> 'note'), '') as note,
      coalesce((value ->> 'useAsCurrentMax')::boolean, false) as use_as_current_max
    from jsonb_array_elements(v_rows)
  )
  insert into public.personal_bests (
    user_id, exercise_id, weight_kg, reps, date, notes, kind,
    sets_current_max, current_max_on, created_at
  )
  select
    v_user_id, p.exercise_id, p.weight_kg, p.reps, p.lifted_on, p.note, 'record',
    p.use_as_current_max or not exists (
      select 1 from public.personal_bests b
      where b.user_id = v_user_id and b.exercise_id = p.exercise_id
        and b.sets_current_max and b.reps <= 10
    ),
    case when p.use_as_current_max and p.lifted_on < p_today then p_today end,
    -- Lightest first, a millisecond apart: created_at breaks ties between
    -- PRs on one day, so the heaviest is the one that counts as latest.
    now() + interval '1 millisecond'
      * row_number() over (order by p.use_as_current_max, p.weight_kg, p.reps)
  from prs p;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- Body unchanged from 20261110001658_add_ai_import_accept.sql apart from the
-- 'prs' branch and pr_count.
create or replace function public.ai_import_accept(
  p_job_id uuid,
  p_reviewed jsonb,
  p_today date
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_claim jsonb := public.ai_import_claim(p_job_id);
  v_type text;
  v_workout_id uuid;
  v_program_id uuid;
  v_pr_count integer;
begin
  if v_claim ->> 'status' = 'accepted' then
    return jsonb_build_object(
      'workout_id', v_claim -> 'workout_id',
      'program_id', v_claim -> 'program_id',
      'pr_count', v_claim -> 'pr_count'
    );
  end if;

  if jsonb_typeof(p_reviewed) is distinct from 'object' then
    raise exception 'invalid_input: the reviewed import is required' using errcode = 'P0001';
  end if;

  select coalesce(j.requested_type, j.detected_type) into v_type
  from public.ai_import_jobs j
  where j.id = p_job_id;

  if v_type = 'prs' then
    v_pr_count := public.ai_import_create_prs(p_reviewed, p_today);
    perform public.ai_import_mark_prs_accepted(p_job_id, v_pr_count);
    return jsonb_build_object('workout_id', null, 'program_id', null, 'pr_count', v_pr_count);
  elsif v_type = 'workout' then
    v_workout_id := public.ai_import_create_workout(p_reviewed, p_today);
  else
    v_program_id := public.ai_import_create_program(p_reviewed);
  end if;

  perform public.ai_import_mark_accepted(p_job_id, v_workout_id, v_program_id);

  return jsonb_build_object('workout_id', v_workout_id, 'program_id', v_program_id, 'pr_count', null);
end;
$$;

-- Default privileges grant every routine to anon.
revoke all on function public.ai_import_mark_prs_accepted(uuid, integer) from public, anon;
revoke all on function public.ai_import_create_prs(jsonb, date) from public, anon;
grant execute on function public.ai_import_mark_prs_accepted(uuid, integer) to authenticated;
grant execute on function public.ai_import_create_prs(jsonb, date) to authenticated;
