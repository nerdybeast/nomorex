-- Set defaults on the official catalog (#215, stage 5 #219): the admin
-- exercise functions read and write default_measure, default_score_measure,
-- default_load and distance_unit (added in 20261205200637_set_measures.sql),
-- and the export carries them, so supabase/catalog/official_exercises.sql
-- can set them.
--
-- admin_create_exercise and admin_update_exercise gain four parameters, so
-- the old signatures are dropped rather than overloaded. The new ones default
-- to null ("no default"); an admin app from before this change that renames
-- an exercise clears its defaults, which is acceptable until launch (see
-- CLAUDE.md, CI/CD).

-- invalid_input for a combination the columns' checks would refuse, worded
-- for the admin rather than as a constraint name.
create or replace function public.check_exercise_defaults(
  p_measure text,
  p_score_measure text,
  p_load text,
  p_distance_unit text
)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_measure is not null and p_measure not in ('reps', 'time', 'distance', 'calories') then
    raise exception 'invalid_input: a measure is reps, time, distance or calories' using errcode = 'P0001';
  end if;
  if p_score_measure is not null and p_score_measure not in ('reps', 'time', 'distance', 'calories') then
    raise exception 'invalid_input: a score is reps, time, distance or calories' using errcode = 'P0001';
  end if;
  if p_score_measure is not null and p_score_measure = coalesce(p_measure, 'reps') then
    raise exception 'invalid_input: the score has to be a different measure from the set''s own'
      using errcode = 'P0001';
  end if;
  if p_load is not null and p_load not in ('weighted', 'bodyweight', 'none') then
    raise exception 'invalid_input: a load is weighted, bodyweight or none' using errcode = 'P0001';
  end if;
  if p_distance_unit is not null and p_distance_unit not in ('metric', 'imperial') then
    raise exception 'invalid_input: a distance unit is metric or imperial' using errcode = 'P0001';
  end if;
end;
$$;

-- The defaults as one object, for audit rows.
create or replace function public.exercise_defaults_json(e public.exercises)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object('measure', e.default_measure, 'score_measure', e.default_score_measure,
                            'load', e.default_load, 'distance_unit', e.distance_unit);
$$;

-- ---------------------------------------------------------------------------
-- admin_list_exercises: the same, plus the defaults (a new return type, so
-- dropped and created again)
-- ---------------------------------------------------------------------------

drop function public.admin_list_exercises(text, boolean, integer, integer);

create function public.admin_list_exercises(
  p_search text default null,
  p_retired boolean default false,
  p_limit integer default 25,
  p_offset integer default 0
)
returns table (
  id uuid,
  slug text,
  name text,
  aliases text[],
  retired_at timestamptz,
  created_at timestamptz,
  default_measure text,
  default_score_measure text,
  default_load text,
  distance_unit text,
  usage_count bigint,
  total_count bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_search text := nullif(public.normalize_exercise_name(p_search), '');
begin
  perform public.require_role('admin');

  return query
  select e.id, e.slug, e.name, e.aliases, e.retired_at, e.created_at,
         e.default_measure, e.default_score_measure, e.default_load, e.distance_unit,
         public.exercise_usage_count(e.id),
         count(*) over ()
  from public.exercises e
  where e.is_predefined
    and (e.retired_at is not null) = coalesce(p_retired, false)
    and (v_search is null
         or strpos(e.slug, v_search) > 0
         or exists (select 1 from unnest(e.match_keys) k where strpos(k, v_search) > 0))
  order by lower(e.name), e.id
  limit greatest(1, least(coalesce(p_limit, 25), 100))
  offset greatest(0, coalesce(p_offset, 0));
end;
$$;

-- ---------------------------------------------------------------------------
-- admin_export_exercises: the catalog file, with the defaults
-- ---------------------------------------------------------------------------

create or replace function public.admin_export_exercises()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_rows text;
begin
  perform public.require_role('admin');

  select string_agg(
           format('  (%L, %L, %s, %s, %s, %s, %s, %s)',
                  e.slug,
                  e.name,
                  case when cardinality(e.aliases) = 0 then '''{}'''
                       else 'array[' || (select string_agg(format('%L', a), ', ' order by o)
                                         from unnest(e.aliases) with ordinality as x(a, o)) || ']'
                  end,
                  case when e.retired_at is null then 'null'
                       else format('%L', to_char(e.retired_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
                  end,
                  case when e.default_measure is null then 'null' else format('%L', e.default_measure) end,
                  case when e.default_score_measure is null then 'null' else format('%L', e.default_score_measure) end,
                  case when e.default_load is null then 'null' else format('%L', e.default_load) end,
                  case when e.distance_unit is null then 'null' else format('%L', e.distance_unit) end),
           E',\n' order by e.slug)
  into v_rows
  from public.exercises e
  where e.is_predefined;

  return
'-- The official exercise catalog: every exercise with is_predefined = true.
--
-- This file is how the catalog survives a database wipe. The live catalog is
-- edited in the app (Profile -> Admin -> Exercises); export it from there and
-- commit the result here, replacing this file. Hand edits are fine too.
--
-- It''s an upsert keyed on slug, so it can be run any number of times, against
-- an empty database or a live one:
--   * local and CI stacks load it on `supabase db reset` (supabase/config.toml
--     [db.seed], before seed.sql, which refers to these exercises by name);
--   * after wiping a hosted project, paste it into the SQL editor once.
-- A row here updates the official exercise with the same slug (name, aliases,
-- retired, set defaults) or creates it. Official exercises missing from the
-- file are left alone, never deleted.
--
-- A slug is permanent: never change one here, or the row becomes a second
-- exercise instead of a rename. retired_at null means active.
--
-- The last four columns are what the Add sets sheet starts on: the measure
-- (reps, time, distance, calories; null is reps), a score (a second measure
-- to record, e.g. a row''s time), the load (weighted, bodyweight, none; null
-- is weighted) and a distance unit that overrides the lifter''s (metric for
-- the ergs, whose screens read in meters).
insert into public.exercises (
  slug, name, aliases, retired_at, is_predefined,
  default_measure, default_score_measure, default_load, distance_unit
)
select slug, name, aliases, retired_at::timestamptz, true,
       default_measure, default_score_measure, default_load, distance_unit
from (values
' || coalesce(v_rows, '') || '
) as catalog (
  slug, name, aliases, retired_at, default_measure, default_score_measure, default_load, distance_unit
)
on conflict (slug) do update
set name = excluded.name,
    aliases = excluded.aliases,
    retired_at = excluded.retired_at,
    default_measure = excluded.default_measure,
    default_score_measure = excluded.default_score_measure,
    default_load = excluded.default_load,
    distance_unit = excluded.distance_unit;
';
end;
$$;

-- ---------------------------------------------------------------------------
-- admin_create_exercise / admin_update_exercise: with the defaults
-- ---------------------------------------------------------------------------

drop function public.admin_create_exercise(text, text, text[]);

create function public.admin_create_exercise(
  p_slug text,
  p_name text,
  p_aliases text[] default '{}',
  p_default_measure text default null,
  p_default_score_measure text default null,
  p_default_load text default null,
  p_distance_unit text default null
)
returns table (id uuid, custom_name_count bigint)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_slug text := btrim(coalesce(p_slug, ''));
  v_row public.exercises;
begin
  perform public.require_role('admin');
  perform public.check_exercise_name(p_name);
  perform public.check_exercise_defaults(p_default_measure, p_default_score_measure, p_default_load, p_distance_unit);

  if v_slug !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
    raise exception 'invalid_input: a slug is lowercase letters and numbers joined by underscores, like clean_and_jerk'
      using errcode = 'P0001';
  end if;
  if exists (select 1 from public.exercises e where e.slug = v_slug) then
    raise exception 'duplicate: the slug % is already taken (slugs are never reused, even when retired)', v_slug
      using errcode = 'P0001';
  end if;

  insert into public.exercises (
    slug, name, aliases, is_predefined, default_measure, default_score_measure, default_load, distance_unit
  )
  values (v_slug, p_name, coalesce(p_aliases, '{}'), true,
          p_default_measure, p_default_score_measure, p_default_load, p_distance_unit)
  returning * into v_row;

  insert into public.admin_audit_log (actor_id, action, details)
  values ((select auth.uid()), 'exercise_created',
          jsonb_build_object('exercise_id', v_row.id, 'slug', v_row.slug, 'name', v_row.name,
                             'aliases', to_jsonb(v_row.aliases),
                             'defaults', public.exercise_defaults_json(v_row)));

  return query
  select v_row.id,
         (select count(distinct e.user_id)
          from public.exercises e
          where not e.is_predefined and e.match_keys && v_row.match_keys);
end;
$$;

drop function public.admin_update_exercise(uuid, text, text[]);

-- Renames an official exercise, replaces its aliases and sets its defaults
-- (null clears one). The slug never changes.
create function public.admin_update_exercise(
  p_exercise_id uuid,
  p_name text,
  p_aliases text[] default '{}',
  p_default_measure text default null,
  p_default_score_measure text default null,
  p_default_load text default null,
  p_distance_unit text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old public.exercises;
  v_new public.exercises;
begin
  perform public.require_role('admin');
  perform public.check_exercise_name(p_name);
  perform public.check_exercise_defaults(p_default_measure, p_default_score_measure, p_default_load, p_distance_unit);
  v_old := public.lock_official_exercise(p_exercise_id);

  update public.exercises
  set name = p_name,
      aliases = coalesce(p_aliases, '{}'),
      default_measure = p_default_measure,
      default_score_measure = p_default_score_measure,
      default_load = p_default_load,
      distance_unit = p_distance_unit
  where id = p_exercise_id
  returning * into v_new;

  if v_new.name is distinct from v_old.name
     or v_new.aliases is distinct from v_old.aliases
     or public.exercise_defaults_json(v_new) is distinct from public.exercise_defaults_json(v_old) then
    insert into public.admin_audit_log (actor_id, action, details)
    values ((select auth.uid()), 'exercise_updated',
            jsonb_build_object('exercise_id', v_new.id, 'slug', v_new.slug,
                               'old_name', v_old.name, 'name', v_new.name,
                               'old_aliases', to_jsonb(v_old.aliases), 'aliases', to_jsonb(v_new.aliases),
                               'old_defaults', public.exercise_defaults_json(v_old),
                               'defaults', public.exercise_defaults_json(v_new)));
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges. Default privileges grant every routine to anon and public.
-- ---------------------------------------------------------------------------

revoke all on function public.check_exercise_defaults(text, text, text, text) from public, anon, authenticated;
revoke all on function public.exercise_defaults_json(public.exercises) from public, anon, authenticated;
revoke all on function public.admin_list_exercises(text, boolean, integer, integer) from public, anon;
revoke all on function public.admin_create_exercise(text, text, text[], text, text, text, text) from public, anon;
revoke all on function public.admin_update_exercise(uuid, text, text[], text, text, text, text) from public, anon;

grant execute on function public.admin_list_exercises(text, boolean, integer, integer) to authenticated;
grant execute on function public.admin_create_exercise(text, text, text[], text, text, text, text) to authenticated;
grant execute on function public.admin_update_exercise(uuid, text, text[], text, text, text, text) to authenticated;
