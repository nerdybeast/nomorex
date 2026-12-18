-- An import read with the lifter's own key (#245) can be read in parts: a
-- planning call, then a call per run of weeks. That takes longer than the
-- hosted worker's max_job_seconds (180), past which ai_import_start and the
-- sweep marked any job, own-key ones included, as abandoned. A long own-key
-- run could be failed while the app was still reading it, and its result then
-- refused (not_processing). Own-key runs now get their own window, in
-- ai_import_run_deadline(); the app's AiImportJob.deadline() matches it
-- (kOwnKeyMaxJobSeconds), and its read times out before it.

create or replace function public.ai_import_run_deadline(
  p_provider text,
  p_started_at timestamptz,
  p_max_job_seconds integer
) returns timestamptz
language sql
immutable
set search_path = ''
as $$
  select p_started_at + make_interval(
    secs => case when p_provider = 'hosted' then p_max_job_seconds else 1200 end
  )
$$;

revoke all on function public.ai_import_run_deadline(text, timestamptz, integer) from public, anon;
grant execute on function public.ai_import_run_deadline(text, timestamptz, integer) to authenticated, service_role;

-- Body unchanged from 20261129200544_import_history.sql apart from the
-- abandoned rule, which now goes by each job's own deadline.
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

revoke all on function public.ai_import_start(uuid, text, jsonb) from public, anon;
grant execute on function public.ai_import_start(uuid, text, jsonb) to authenticated;

-- Body unchanged from 20261129200544_import_history.sql apart from the
-- abandoned rule, as above.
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
    and public.ai_import_run_deadline(j.provider, j.started_at, l.max_job_seconds) < now();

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

revoke all on function public.ai_import_sweep() from public, anon, authenticated;
grant execute on function public.ai_import_sweep() to service_role;
