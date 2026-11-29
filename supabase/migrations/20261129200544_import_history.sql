-- Import history and imports side by side.
--
-- The import screen lists every import with what became of it, and several
-- can run at once:
--  - ai_import_limits.max_concurrent replaces the one-running rule for hosted
--    imports (ai_import_check refuses with 'active_import' at the cap).
--  - A new status, 'cancelled', for a run the lifter stopped
--    (ai_import_cancel), on either path.
--  - ai_import_jobs.source names a run by its files ("3 photos",
--    "week-1.pdf + 3 more") until it has a title.
--  - Runs with the lifter's own key get a row when they start
--    (ai_import_begin) and finish through ai_import_save_result(p_job_id) or
--    ai_import_fail, so a run the app was closed during shows as stopped
--    rather than vanishing.

-- ---------------------------------------------------------------------------
-- Columns and constraints
-- ---------------------------------------------------------------------------

-- One running import per user was a unique index; the cap below replaces it,
-- counted under ai_import_start's per-user lock.
drop index public.ai_import_jobs_one_active_per_user;

alter table public.ai_import_limits
  add column max_concurrent integer not null default 3 check (max_concurrent > 0);

alter table public.ai_import_jobs
  drop constraint ai_import_jobs_status_check,
  add constraint ai_import_jobs_status_check
    check (status in ('processing', 'ready', 'failed', 'accepted', 'discarded', 'replaced', 'cancelled')),
  drop constraint ai_import_jobs_failure_code_check,
  add constraint ai_import_jobs_failure_code_check
    check (failure_code in (
      'no_workout_found', 'invalid_file', 'unreadable_file', 'timeout',
      'model_error', 'invalid_output', 'internal_error', 'abandoned',
      -- Only runs with the lifter's own key: their provider refused the key,
      -- or the account is out of credit or quota.
      'key_refused', 'quota'
    )),
  -- File names only, never their contents: what the import list calls a run
  -- until the model has given it a title.
  add column source jsonb
    check (source is null or (jsonb_typeof(source) = 'object' and pg_catalog.octet_length(source::text) <= 4096));

-- Checked by every function that writes it.
create or replace function public.ai_import_valid_source(p_source jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_source is null or (
    jsonb_typeof(p_source) = 'object'
    and pg_catalog.octet_length(p_source::text) <= 4096
    and p_source ->> 'kind' in ('images', 'pdfs')
    and jsonb_typeof(p_source -> 'count') = 'number'
    and (p_source -> 'names' is null or jsonb_typeof(p_source -> 'names') = 'array')
  );
$$;

revoke all on function public.ai_import_valid_source(jsonb) from public, anon;
grant execute on function public.ai_import_valid_source(jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- Caps: up to max_concurrent hosted runs at once
-- ---------------------------------------------------------------------------

-- Body unchanged from 20261126021010_ai_import_save_result.sql apart from the
-- active_import test and max_concurrent in the answer.
create or replace function public.ai_import_check()
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_limits public.ai_import_limits%rowtype;
  v_day_start timestamptz := date_trunc('day', now() at time zone 'UTC') at time zone 'UTC';
  v_next_day timestamptz :=
    (date_trunc('day', now() at time zone 'UTC') + interval '1 day') at time zone 'UTC';
  v_month_start timestamptz := date_trunc('month', now() at time zone 'UTC') at time zone 'UTC';
  v_next_month timestamptz :=
    (date_trunc('month', now() at time zone 'UTC') + interval '1 month') at time zone 'UTC';
  v_dead_before timestamptz;
  v_active integer;
  v_daily integer;
  v_monthly integer;
  v_failures integer;
  v_reason text;
  v_resets_at timestamptz;
begin
  if v_user_id is null then
    raise exception 'not_authenticated: sign in required' using errcode = 'P0001';
  end if;

  select * into v_limits from public.ai_import_limits;
  if not found then
    return jsonb_build_object('allowed', false, 'reason', 'imports_disabled');
  end if;

  v_dead_before := now() - make_interval(secs => v_limits.max_job_seconds);

  -- Failed runs that were later replaced still count: status isn't consulted
  -- for the uncounted failures, or re-running would erase them.
  select
    count(*) filter (where j.status = 'processing' and j.started_at >= v_dead_before),
    count(*) filter (where j.started_at >= v_day_start and j.counts_toward_limits
      and not (j.status = 'processing' and j.started_at < v_dead_before)),
    count(*) filter (where j.started_at >= v_month_start and j.counts_toward_limits
      and not (j.status = 'processing' and j.started_at < v_dead_before)),
    count(*) filter (where j.started_at >= v_day_start and (
      (not j.counts_toward_limits and j.failure_code is not null)
      or (j.status = 'processing' and j.started_at < v_dead_before)
    ))
  into v_active, v_daily, v_monthly, v_failures
  from public.ai_import_jobs j
  where j.user_id = v_user_id
    and j.provider = 'hosted'
    and (j.started_at >= v_month_start or j.status = 'processing');

  if not v_limits.enabled then
    v_reason := 'imports_disabled';
  elsif not exists (
    select 1 from public.ai_import_consents c where c.user_id = v_user_id
  ) then
    v_reason := 'consent_required';
  elsif v_active >= v_limits.max_concurrent then
    v_reason := 'active_import';
  elsif v_monthly >= v_limits.monthly_limit then
    v_reason := 'monthly_limit';
    v_resets_at := v_next_month;
  elsif v_daily >= v_limits.daily_limit then
    v_reason := 'daily_limit';
    v_resets_at := v_next_day;
  elsif v_failures >= v_limits.uncounted_failure_daily_limit then
    v_reason := 'failure_limit';
    v_resets_at := v_next_day;
  end if;

  return jsonb_build_object(
    'allowed', v_reason is null,
    'reason', v_reason,
    'resets_at', v_resets_at,
    'daily_used', v_daily,
    'daily_limit', v_limits.daily_limit,
    'monthly_used', v_monthly,
    'monthly_limit', v_limits.monthly_limit,
    'max_concurrent', v_limits.max_concurrent
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Hosted start, with the run's files named
-- ---------------------------------------------------------------------------

-- Replaces ai_import_start(uuid, text). Body unchanged from
-- 20261109043825_add_ai_import_foundation.sql apart from storing p_source and
-- letting a cancelled run be started again.
drop function public.ai_import_start(uuid, text);

create function public.ai_import_start(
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
  if p_requested_type is not null and p_requested_type not in ('workout', 'program') then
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
    and j.started_at < now() - make_interval(secs => l.max_job_seconds);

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

revoke all on function public.ai_import_start(uuid, text, jsonb) from public, anon;
grant execute on function public.ai_import_start(uuid, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- A hosted run's outcome, after a cancel
-- ---------------------------------------------------------------------------

-- Body unchanged from 20261109043825_add_ai_import_foundation.sql apart from
-- returning quietly on a cancelled job: the worker can't be stopped mid-call,
-- and its answer simply arrives too late to matter.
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
  if p_result is not null and coalesce(p_detected_type, '') not in ('workout', 'program') then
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

-- ---------------------------------------------------------------------------
-- Runs with the lifter's own key: begin, save, fail
-- ---------------------------------------------------------------------------

-- Opens a processing job for a run the app is about to make with the lifter's
-- own key, so the run is listed while it reads. Like ai_import_save_result it
-- needs no consent, files or cap; unfinished runs are bounded instead.
--
-- Re-running (a retry, or the other type) passes the same import_id and
-- replaces the current run. A run still processing can be replaced too: it's
-- one the app was closed during, since this device would otherwise be
-- running it.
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
  if p_requested_type is not null and p_requested_type not in ('workout', 'program') then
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

revoke all on function public.ai_import_begin(uuid, text, text, jsonb) from public, anon;
grant execute on function public.ai_import_begin(uuid, text, text, jsonb) to authenticated;

-- Replaces ai_import_save_result without p_job_id. Without a job it works as
-- before (inserting a finished run); with one it completes that begun run.
drop function public.ai_import_save_result(uuid, text, jsonb, text, text, text, integer, integer);

create function public.ai_import_save_result(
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
  if coalesce(p_detected_type, '') not in ('workout', 'program') then
    raise exception 'invalid_input: a result needs a detected type' using errcode = 'P0001';
  end if;
  if p_requested_type is not null and p_requested_type not in ('workout', 'program') then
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

revoke all on function public.ai_import_save_result(uuid, text, jsonb, text, text, text, integer, integer, uuid)
  from public, anon;
grant execute on function public.ai_import_save_result(uuid, text, jsonb, text, text, text, integer, integer, uuid)
  to authenticated;

-- A begun run with the lifter's own key that didn't produce a result. Hosted
-- runs fail through ai_import_finish, which decides whether they count.
create or replace function public.ai_import_fail(
  p_job_id uuid,
  p_failure_code text,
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
  if coalesce(p_failure_code, '') not in (
    'no_workout_found', 'invalid_output', 'timeout', 'model_error', 'internal_error', 'key_refused', 'quota'
  ) then
    raise exception 'invalid_input: unknown failure code' using errcode = 'P0001';
  end if;

  select * into v_job
  from public.ai_import_jobs j
  where j.id = p_job_id and j.user_id = v_user_id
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
  set status = 'failed',
      failure_code = p_failure_code,
      finished_at = now(),
      input_tokens = p_input_tokens,
      output_tokens = p_output_tokens,
      model = p_model
  where id = p_job_id;
end;
$$;

revoke all on function public.ai_import_fail(uuid, text, integer, integer, text) from public, anon;
grant execute on function public.ai_import_fail(uuid, text, integer, integer, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Cancel, on either path
-- ---------------------------------------------------------------------------

-- Stops listing a run as running. A hosted worker can't be interrupted, so its
-- model call may still finish (ai_import_finish then records only the tokens),
-- and a cancelled hosted run keeps counting toward the caps it already used.
-- Repeating a cancel is harmless.
create or replace function public.ai_import_cancel(p_job_id uuid)
returns void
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
  if v_job.status = 'cancelled' then
    return;
  end if;
  if v_job.status <> 'processing' then
    raise exception 'not_processing: import job % already finished', p_job_id
      using errcode = 'P0001';
  end if;

  update public.ai_import_jobs
  set status = 'cancelled', finished_at = now()
  where id = p_job_id;
end;
$$;

revoke all on function public.ai_import_cancel(uuid) from public, anon;
grant execute on function public.ai_import_cancel(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Discard: cancelled runs, and runs the app was closed during
-- ---------------------------------------------------------------------------

-- Body unchanged from 20261109043825_add_ai_import_foundation.sql apart from
-- the statuses it accepts.
create or replace function public.ai_import_discard(p_job_id uuid)
returns void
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
  if v_job.status = 'discarded' then
    return;
  end if;
  if not (v_job.status in ('ready', 'failed', 'cancelled')
          or (v_job.status = 'processing' and v_job.provider <> 'hosted')) then
    raise exception 'not_discardable: import job % cannot be discarded', p_job_id
      using errcode = 'P0001';
  end if;

  update public.ai_import_jobs set status = 'discarded', finished_at = coalesce(finished_at, now())
  where id = p_job_id;
  delete from public.ai_import_results where job_id = p_job_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Cleanup: cancelled runs are discarded after the retention period too
-- ---------------------------------------------------------------------------

-- Body unchanged from 20261110033929_add_ai_import_cleanup.sql apart from
-- 'cancelled' in the statuses discarded after 7 days.
create or replace function public.ai_import_sweep()
returns table (user_id text, import_id text)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_retention constant interval := interval '7 days';
begin
  -- A worker that died mid-run never records its outcome. Same rule as
  -- ai_import_start applies per user: failed, and not counted.
  update public.ai_import_jobs j
  set status = 'failed',
      failure_code = 'abandoned',
      counts_toward_limits = false,
      finished_at = now()
  from public.ai_import_limits l
  where j.status = 'processing'
    and j.started_at < now() - make_interval(secs => l.max_job_seconds);

  -- Finished but never reviewed or dismissed: treat as discarded. The row
  -- stays, because the caps count it.
  update public.ai_import_jobs j
  set status = 'discarded'
  where j.status in ('ready', 'failed', 'cancelled')
    and coalesce(j.finished_at, j.started_at) < now() - v_retention;

  -- Only a ready job's result is still needed. The status transitions already
  -- delete the rest; this catches any left behind.
  delete from public.ai_import_results r
  using public.ai_import_jobs j
  where r.job_id = j.id
    and j.status <> 'ready';

  -- Folders to empty: those whose import is accepted or discarded (retrying
  -- any deletion the app couldn't finish), and those that never got a job
  -- and haven't been written to for the retention period. A modified client
  -- can upload without starting a job.
  return query
  with folders as (
    select
      (storage.foldername(o.name))[1] as user_part,
      (storage.foldername(o.name))[2] as import_part,
      max(o.created_at) as last_upload
    from storage.objects o
    where o.bucket_id = 'ai-imports'
    group by 1, 2
  )
  select f.user_part, f.import_part
  from folders f
  left join public.ai_import_jobs j
    on j.user_id::text = f.user_part
    and j.import_id::text = f.import_part
    and j.status <> 'replaced'
  where f.user_part is not null
    and f.import_part is not null
    and (
      j.status in ('accepted', 'discarded')
      or (j.id is null and f.last_upload < now() - v_retention)
    )
  order by 1, 2;
end;
$$;

