-- The catalog of AI models lifters can run with their own key (#258, stage 1 of
-- #257). An admin adds a model, admins and testers try it, then it's opened to
-- everyone; turning it off hides it from all of them.
--
-- Same shape as the other admin features: nothing here is writable by a
-- client, and the admin_* functions check the role, then log each change.
-- Hosted imports aren't covered: their model is in supabase/functions/ai.

insert into public.roles (name, description)
values ('tester', 'Tries AI models before they''re available to everyone.');

-- ---------------------------------------------------------------------------
-- Table
-- ---------------------------------------------------------------------------

create table public.ai_models (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (provider in ('gemini', 'anthropic', 'openai')),
  -- The provider's own name, without Genkit's "anthropic/" prefix.
  api_name text not null check (api_name ~ '^[A-Za-z0-9][A-Za-z0-9._:-]{0,99}$'),
  display_name text not null check (display_name = btrim(display_name) and length(display_name) between 1 and 60),
  -- Shown to lifters under the name.
  note text check (note = btrim(note) and length(note) between 1 and 140),
  -- Off is off for everyone, admins and testers included.
  enabled boolean not null default true,
  -- False: only admins and testers can use it.
  is_public boolean not null default false,
  -- "Recommended": what lifters who haven't picked a model use.
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (provider, api_name),
  constraint ai_models_default_is_usable check (not is_default or (enabled and is_public))
);

create unique index ai_models_one_default_per_provider
  on public.ai_models (provider) where is_default;

create trigger ai_models_set_updated_at
  before update on public.ai_models
  for each row execute function public.set_updated_at();

alter table public.ai_models enable row level security;
revoke all on public.ai_models from anon, authenticated;
grant select on public.ai_models to authenticated;

-- Admins see models that are off through admin_list_ai_models, so what the app
-- reads here is always what this user may use.
create policy ai_models_select on public.ai_models
  for select to authenticated
  using (
    enabled
    and (is_public or (select public.has_role('admin')) or (select public.has_role('tester')))
  );

-- The names built into the app (kCloudModels in lib/features/ai/core/ai_task.dart),
-- which it falls back to when it can't load this table. Each must be added by a
-- migration, or ai_import_begin refuses it; model_catalog_seed_test.dart checks.
-- The defaults are the ones that read imports today. The two small models have
-- only ever tested keys, so they start with testers.
insert into public.ai_models (provider, api_name, display_name, is_public, is_default)
values
  ('gemini', 'gemini-3.5-flash', 'Gemini 3.5 Flash', true, true),
  ('anthropic', 'claude-sonnet-5-5', 'Claude Sonnet 5.5', true, true),
  ('anthropic', 'claude-haiku-5-5', 'Claude Haiku 5.5', false, false),
  ('openai', 'gpt-5.5', 'GPT-5.5', true, true),
  ('openai', 'gpt-5.4-mini', 'GPT-5.4 mini', false, false);

-- ---------------------------------------------------------------------------
-- Helpers (not callable by clients)
-- ---------------------------------------------------------------------------

-- Whether the caller may use a model now. The same rule as the select policy,
-- which doesn't apply inside a SECURITY DEFINER function.
create function public.ai_model_usable(p_provider text, p_api_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.ai_models m
    where m.provider = p_provider and m.api_name = p_api_name
      and m.enabled
      and (m.is_public or public.has_role('admin') or public.has_role('tester'))
  );
$$;

-- One catalog change at a time, so two admins recommending different models
-- can't collide. Reads aren't blocked.
create function public.lock_ai_models()
returns void
language sql
security definer
set search_path = ''
as $$
  select pg_advisory_xact_lock(hashtext('public.ai_models'));
$$;

-- "Who can use it", the admin's one choice for the enabled and is_public flags.
create function public.ai_model_audience(p_enabled boolean, p_is_public boolean)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when not p_enabled then 'off' when p_is_public then 'everyone' else 'testers' end;
$$;

create function public.check_ai_model_input(p_display_name text, p_note text, p_audience text, p_recommended boolean)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if coalesce(btrim(p_display_name), '') = '' then
    raise exception 'invalid_input: a model needs a display name' using errcode = 'P0001';
  end if;
  if length(btrim(p_display_name)) > 60 then
    raise exception 'invalid_input: keep the display name to 60 characters' using errcode = 'P0001';
  end if;
  if length(btrim(p_note)) > 140 then
    raise exception 'invalid_input: keep the note to 140 characters' using errcode = 'P0001';
  end if;
  if coalesce(p_audience, '') not in ('off', 'testers', 'everyone') then
    raise exception 'invalid_input: choose who can use the model' using errcode = 'P0001';
  end if;
  if p_recommended is null then
    raise exception 'invalid_input: recommended must be true or false' using errcode = 'P0001';
  end if;
  if p_recommended and p_audience <> 'everyone' then
    raise exception 'invalid_input: the recommended model has to be available to everyone' using errcode = 'P0001';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin functions
-- ---------------------------------------------------------------------------

-- Every model, off ones included, the recommended one first in each provider.
create function public.admin_list_ai_models()
returns setof public.ai_models
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.require_role('admin');
  return query
  select m.* from public.ai_models m
  order by m.provider, m.is_default desc, lower(m.display_name), m.api_name;
end;
$$;

-- Adds a model, for admins and testers unless told otherwise. Recommending it
-- replaces the provider's current recommended model.
create function public.admin_create_ai_model(
  p_provider text,
  p_api_name text,
  p_display_name text,
  p_note text default null,
  p_audience text default 'testers',
  p_recommended boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_api_name text := btrim(coalesce(p_api_name, ''));
  v_replaced text;
  v_row public.ai_models;
begin
  perform public.require_role('admin');
  if coalesce(p_provider, '') not in ('gemini', 'anthropic', 'openai') then
    raise exception 'invalid_input: unknown provider' using errcode = 'P0001';
  end if;
  if v_api_name !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{0,99}$' then
    raise exception 'invalid_input: enter the API name as the provider writes it, like claude-sonnet-5-5'
      using errcode = 'P0001';
  end if;
  perform public.check_ai_model_input(p_display_name, p_note, p_audience, p_recommended);
  perform public.lock_ai_models();

  if exists (select 1 from public.ai_models m where m.provider = p_provider and m.api_name = v_api_name) then
    raise exception 'duplicate: % is already in the list', v_api_name using errcode = 'P0001';
  end if;

  if p_recommended then
    update public.ai_models set is_default = false
    where provider = p_provider and is_default
    returning api_name into v_replaced;
  end if;

  insert into public.ai_models (provider, api_name, display_name, note, enabled, is_public, is_default)
  values (p_provider, v_api_name, btrim(p_display_name), nullif(btrim(p_note), ''),
          p_audience <> 'off', p_audience = 'everyone', p_recommended)
  returning * into v_row;

  insert into public.admin_audit_log (actor_id, action, details)
  values ((select auth.uid()), 'ai_model_created',
          jsonb_build_object('model_id', v_row.id, 'provider', v_row.provider, 'api_name', v_row.api_name,
                             'name', v_row.display_name, 'note', v_row.note, 'audience', p_audience,
                             'recommended', v_row.is_default, 'replaced_recommended', v_replaced));
  return v_row.id;
end;
$$;

-- Saves the edit form in one go: name, note, who can use it and recommended.
-- The API name never changes; a typo is fixed by deleting and adding again.
create function public.admin_update_ai_model(
  p_model_id uuid,
  p_display_name text,
  p_note text,
  p_audience text,
  p_recommended boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old public.ai_models;
  v_new public.ai_models;
  v_replaced text;
begin
  perform public.require_role('admin');
  perform public.lock_ai_models();

  select * into v_old from public.ai_models where id = p_model_id for update;
  if not found then
    raise exception 'not_found: that model no longer exists' using errcode = 'P0001';
  end if;
  if v_old.is_default and (p_audience is distinct from 'everyone' or p_recommended is distinct from true) then
    raise exception 'in_use: % is the recommended model. Recommend another one first.', v_old.display_name
      using errcode = 'P0001';
  end if;
  perform public.check_ai_model_input(p_display_name, p_note, p_audience, p_recommended);

  if p_recommended and not v_old.is_default then
    update public.ai_models set is_default = false
    where provider = v_old.provider and is_default
    returning api_name into v_replaced;
  end if;

  update public.ai_models
  set display_name = btrim(p_display_name),
      note = nullif(btrim(p_note), ''),
      enabled = p_audience <> 'off',
      is_public = p_audience = 'everyone',
      is_default = p_recommended
  where id = p_model_id
    and (display_name, note, public.ai_model_audience(enabled, is_public), is_default)
        is distinct from (btrim(p_display_name), nullif(btrim(p_note), ''), p_audience, p_recommended)
  returning * into v_new;
  if not found then
    return;
  end if;

  insert into public.admin_audit_log (actor_id, action, details)
  values ((select auth.uid()), 'ai_model_updated',
          jsonb_build_object('model_id', v_new.id, 'provider', v_new.provider, 'api_name', v_new.api_name,
                             'old_name', v_old.display_name, 'name', v_new.display_name,
                             'old_note', v_old.note, 'note', v_new.note,
                             'old_audience', public.ai_model_audience(v_old.enabled, v_old.is_public),
                             'audience', p_audience,
                             'old_recommended', v_old.is_default, 'recommended', v_new.is_default,
                             'replaced_recommended', v_replaced));
end;
$$;

-- Nothing references a model: import jobs keep the name they ran with.
create function public.admin_delete_ai_model(p_model_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.ai_models;
begin
  perform public.require_role('admin');
  perform public.lock_ai_models();

  select * into v_row from public.ai_models where id = p_model_id for update;
  if not found then
    raise exception 'not_found: that model no longer exists' using errcode = 'P0001';
  end if;
  if v_row.is_default then
    raise exception 'in_use: % is the recommended model. Recommend another one first.', v_row.display_name
      using errcode = 'P0001';
  end if;

  delete from public.ai_models where id = p_model_id;

  insert into public.admin_audit_log (actor_id, action, details)
  values ((select auth.uid()), 'ai_model_deleted',
          jsonb_build_object('model_id', v_row.id, 'provider', v_row.provider, 'api_name', v_row.api_name,
                             'name', v_row.display_name));
end;
$$;

-- ---------------------------------------------------------------------------
-- Imports with the lifter's own key
-- ---------------------------------------------------------------------------

-- Body from 20261228033917_import_prs.sql, plus p_model: the name the run will
-- use, with or without Genkit's prefix, as ai_import_save_result records it.
-- A model this user can't use is refused, and so is one that isn't in the
-- table, which is what deleting it means. App versions from before the model
-- picker send no model and are still accepted. Dropped first because an
-- overload would make the call ambiguous for PostgREST.
drop function public.ai_import_begin(uuid, text, text, jsonb);

create function public.ai_import_begin(
  p_import_id uuid,
  p_provider text,
  p_requested_type text default null,
  p_source jsonb default null,
  p_model text default null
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
  -- Before anything is replaced, so a refused re-run leaves the last one alone.
  if p_model is not null and p_provider <> 'on_device'
     and not public.ai_model_usable(p_provider, regexp_replace(p_model, '^[^/]*/', '')) then
    raise exception 'model_unavailable: % can''t be used for imports', p_model
      using errcode = 'P0001';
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
    user_id, import_id, status, provider, requested_type, counts_toward_limits, source, model
  ) values (
    v_user_id, p_import_id, 'processing', p_provider, p_requested_type, false,
    coalesce(p_source, v_previous.source), p_model
  )
  returning id into v_job_id;

  return v_job_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges. Default privileges grant every routine to anon and public.
-- ---------------------------------------------------------------------------

revoke all on function public.ai_model_usable(text, text) from public, anon, authenticated;
revoke all on function public.lock_ai_models() from public, anon, authenticated;
revoke all on function public.ai_model_audience(boolean, boolean) from public, anon, authenticated;
revoke all on function public.check_ai_model_input(text, text, text, boolean) from public, anon, authenticated;
revoke all on function public.admin_list_ai_models() from public, anon;
revoke all on function public.admin_create_ai_model(text, text, text, text, text, boolean) from public, anon;
revoke all on function public.admin_update_ai_model(uuid, text, text, text, boolean) from public, anon;
revoke all on function public.admin_delete_ai_model(uuid) from public, anon;
revoke all on function public.ai_import_begin(uuid, text, text, jsonb, text) from public, anon;

grant execute on function public.admin_list_ai_models() to authenticated;
grant execute on function public.admin_create_ai_model(text, text, text, text, text, boolean) to authenticated;
grant execute on function public.admin_update_ai_model(uuid, text, text, text, boolean) to authenticated;
grant execute on function public.admin_delete_ai_model(uuid) to authenticated;
grant execute on function public.ai_import_begin(uuid, text, text, jsonb, text) to authenticated;
