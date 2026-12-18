-- Own-key import runs get a longer window than hosted ones before they count
-- as abandoned (20261215022636_own_key_import_run_window.sql, #245): a long
-- program is read in parts and can run well past max_job_seconds.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as a_id;

create temp table runs (label text primary key, import_id uuid default gen_random_uuid()) on commit drop;
insert into runs (label) values ('hosted_5m'), ('own_5m'), ('own_25m');

insert into public.ai_import_jobs (user_id, import_id, status, provider, counts_toward_limits, started_at)
select t.a_id, r.import_id, 'processing', v.provider, v.provider = 'hosted', now() - v.ago
from t, runs r
join (values
  ('hosted_5m', 'hosted', interval '5 minutes'),
  ('own_5m', 'anthropic', interval '5 minutes'),
  ('own_25m', 'gemini', interval '25 minutes')
) v(label, provider, ago) on v.label = r.label;

create function pg_temp.status(p_label text) returns text language sql as $$
  select j.status || coalesce(':' || j.failure_code, '')
  from public.ai_import_jobs j join runs using (import_id) where runs.label = p_label
$$;

select is(
  public.ai_import_run_deadline('hosted', '2026-01-01 00:00:00+00', 180),
  '2026-01-01 00:03:00+00'::timestamptz,
  'a hosted run has max_job_seconds');
select is(
  public.ai_import_run_deadline('openai', '2026-01-01 00:00:00+00', 180),
  '2026-01-01 00:20:00+00'::timestamptz,
  'an own-key run has 20 minutes');

select count(*) from public.ai_import_sweep();

select is(pg_temp.status('hosted_5m'), 'failed:abandoned', 'a hosted run past its window is abandoned');
select is(pg_temp.status('own_5m'), 'processing', 'an own-key run five minutes in is left reading');
select is(pg_temp.status('own_25m'), 'failed:abandoned', 'an own-key run past 20 minutes is abandoned');

select ok(
  not has_function_privilege('anon', 'public.ai_import_run_deadline(text, timestamptz, integer)', 'execute'),
  'anon cannot call it');

select * from finish();
rollback;
