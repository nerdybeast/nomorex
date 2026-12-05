-- The official exercise catalog: every exercise with is_predefined = true.
--
-- This file is how the catalog survives a database wipe. The live catalog is
-- edited in the app (Profile -> Admin -> Exercises); export it from there and
-- commit the result here, replacing this file. Hand edits are fine too.
--
-- It's an upsert keyed on slug, so it can be run any number of times, against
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
-- to record, e.g. a row's time), the load (weighted, bodyweight, none; null
-- is weighted) and a distance unit that overrides the lifter's (metric for
-- the ergs, whose screens read in meters).
insert into public.exercises (
  slug, name, aliases, retired_at, is_predefined,
  default_measure, default_score_measure, default_load, distance_unit
)
select slug, name, aliases, retired_at::timestamptz, true,
       default_measure, default_score_measure, default_load, distance_unit
from (values
  ('arnold_press', 'Arnold Press', '{}', null, null, null, null, null),
  ('assault_bike', 'Assault Bike', array['Air Bike', 'Echo Bike'], null, 'calories', null, 'none', null),
  ('back_extension', 'Back Extension', '{}', null, null, null, null, null),
  ('back_squat', 'Back Squat', array['Squat'], null, null, null, null, null),
  ('ball_slam', 'Ball Slam', '{}', null, null, null, null, null),
  ('banded_tke', 'Banded TKE', '{}', null, null, null, null, null),
  ('banded_walk', 'Banded Walk', '{}', null, null, null, null, null),
  ('bench_press', 'Bench Press', array['Bench'], null, null, null, null, null),
  ('bent_row', 'Bent Row', array['Bent Over Row', 'Barbell Row'], null, null, null, null, null),
  ('bicep_curl', 'Bicep Curl', '{}', null, null, null, null, null),
  ('bike_erg', 'BikeErg', array['Bike Erg'], null, 'distance', 'time', 'none', 'metric'),
  ('block_clean', 'Block Clean', '{}', null, null, null, null, null),
  ('block_clean_and_jerk', 'Block Clean and Jerk', array['Block Clean & Jerk'], null, null, null, null, null),
  ('block_power_clean', 'Block Power Clean', '{}', null, null, null, null, null),
  ('block_pull', 'Block Pull', '{}', null, null, null, null, null),
  ('block_snatch', 'Block Snatch', '{}', null, null, null, null, null),
  ('box_jump', 'Box Jump', '{}', null, null, null, null, null),
  ('box_squat', 'Box Squat', '{}', null, null, null, null, null),
  ('broad_jump', 'Broad Jump', '{}', null, null, null, null, null),
  ('bulgarian_split_squat', 'Bulgarian Split Squat', array['BSS', 'Rear Foot Elevated Split Squat'], null, null, null, null, null),
  ('chest_supported_back_flye', 'Chest Supported Back Flye', '{}', null, null, null, null, null),
  ('clean', 'Clean', '{}', null, null, null, null, null),
  ('clean_and_jerk', 'Clean & Jerk', array['C&J', 'Clean and Jerk'], null, null, null, null, null),
  ('clean_deadlift', 'Clean Deadlift', '{}', null, null, null, null, null),
  ('clean_deadlift_below_knee_clean_clean', 'Clean Deadlift + Below Knee Clean + Clean', '{}', null, null, null, null, null),
  ('clean_front_squat_jerk', 'Clean + Front Squat + Jerk', '{}', null, null, null, null, null),
  ('clean_lift_off', 'Clean Lift Off', '{}', null, null, null, null, null),
  ('clean_pull', 'Clean Pull', '{}', null, null, null, null, null),
  ('close_grip_bench', 'Close Grip Bench', array['Close Grip Bench Press'], null, null, null, null, null),
  ('deadlift', 'Deadlift', array['Conventional Deadlift'], null, null, null, null, null),
  ('depth_jump', 'Depth Jump', '{}', null, null, null, null, null),
  ('dumbbell_bench_press', 'Dumbbell Bench Press', array['DB Bench Press'], null, null, null, null, null),
  ('dumbbell_seated_overhead_press', 'Dumbbell Seated Overhead Press', array['DB Seated Overhead Press'], null, null, null, null, null),
  ('dumbbell_single_arm_row', 'Dumbbell Single Arm Row', array['Single Arm Dumbbell Row', 'DB Row'], null, null, null, null, null),
  ('farmer_carry', 'Farmer Carry', array['Farmer''s Carry', 'Farmer''s Walk', 'Farmers Walk'], null, 'distance', null, 'weighted', null),
  ('french_press', 'French Press', '{}', null, null, null, null, null),
  ('front_raise', 'Front Raise', '{}', null, null, null, null, null),
  ('front_squat', 'Front Squat', '{}', null, null, null, null, null),
  ('front_squat_jerk', 'Front Squat + Jerk', '{}', null, null, null, null, null),
  ('ghd_sit_up', 'GHD Sit-Up', array['GHD Sit Up'], null, null, null, null, null),
  ('glute_bridge', 'Glute Bridge', '{}', null, null, null, null, null),
  ('goblet_squat_jump', 'Goblet Squat Jump', '{}', null, null, null, null, null),
  ('hamstring_curl', 'Hamstring Curl', array['Leg Curl'], null, null, null, null, null),
  ('handstand_hold', 'Handstand Hold', '{}', null, null, null, null, null),
  ('hang_below_knee_pull', 'Hang Below Knee Pull', '{}', null, null, null, null, null),
  ('hang_clean', 'Hang Clean', '{}', null, null, null, null, null),
  ('hang_kettlebell_snatch', 'Hang Kettlebell Snatch', '{}', null, null, null, null, null),
  ('hang_power_clean', 'Hang Power Clean', '{}', null, null, null, null, null),
  ('hang_power_snatch', 'Hang Power Snatch', '{}', null, null, null, null, null),
  ('hang_snatch', 'Hang Snatch', '{}', null, null, null, null, null),
  ('hanging_leg_raise', 'Hanging Leg Raise', '{}', null, null, null, null, null),
  ('heaving_hang_power_clean', 'Heaving Hang Power Clean', '{}', null, null, null, null, null),
  ('heaving_hang_power_clean_split_jerk', 'Heaving Hang Power Clean + Split Jerk', '{}', null, null, null, null, null),
  ('hi_lo_carry', 'Hi-Lo Carry', array['Hi Lo Carry'], null, 'distance', null, 'weighted', null),
  ('high_pull', 'High Pull', '{}', null, null, null, null, null),
  ('jerk', 'Jerk', '{}', null, null, null, null, null),
  ('jumping_lunge', 'Jumping Lunge', '{}', null, null, null, null, null),
  ('kettlebell_swing', 'Kettlebell Swing', array['KB Swing'], null, null, null, null, null),
  ('lateral_raise', 'Lateral Raise', '{}', null, null, null, null, null),
  ('leg_press', 'Leg Press', '{}', null, null, null, null, null),
  ('leg_raise', 'Leg Raise', '{}', null, null, null, null, null),
  ('muscle_snatch', 'Muscle Snatch', '{}', null, null, null, null, null),
  ('muscle_snatch_overhead_squat', 'Muscle Snatch + Overhead Squat', '{}', null, null, null, null, null),
  ('narrow_stance_squat', 'Narrow Stance Squat', '{}', null, null, null, null, null),
  ('overhead_carry', 'Overhead Carry', '{}', null, 'distance', null, 'weighted', null),
  ('overhead_press', 'Overhead Press', array['OHP'], null, null, null, null, null),
  ('overhead_squat', 'Overhead Squat', array['OHS'], null, null, null, null, null),
  ('pause_squat', 'Pause Squat', '{}', null, null, null, null, null),
  ('plank', 'Plank', '{}', null, 'time', null, 'none', null),
  ('power_clean', 'Power Clean', '{}', null, null, null, null, null),
  ('power_clean_and_jerk', 'Power Clean and Jerk', array['Power Clean & Jerk'], null, null, null, null, null),
  ('power_clean_below_knee_power_clean', 'Power Clean + Below Knee Power Clean', '{}', null, null, null, null, null),
  ('power_clean_hang_clean_and_jerk', 'Power Clean + Hang Clean and Jerk', '{}', null, null, null, null, null),
  ('power_clean_power_jerk', 'Power Clean + Power Jerk', '{}', null, null, null, null, null),
  ('power_clean_push_press', 'Power Clean + Push Press', '{}', null, null, null, null, null),
  ('power_clean_split_jerk', 'Power Clean + Split Jerk', '{}', null, null, null, null, null),
  ('power_jerk', 'Power Jerk', '{}', null, null, null, null, null),
  ('power_snatch', 'Power Snatch', '{}', null, null, null, null, null),
  ('pull_down', 'Pull-Down', array['Lat Pulldown', 'Pulldown'], null, null, null, null, null),
  ('pull_up', 'Pull-Up', array['Pull Up', 'Pullup'], null, null, null, null, null),
  ('push_press', 'Push Press', '{}', null, null, null, null, null),
  ('push_up', 'Push-Up', array['Push Up', 'Pushup'], null, null, null, null, null),
  ('ring_row', 'Ring Row', '{}', null, null, null, null, null),
  ('romanian_deadlift', 'Romanian Deadlift', array['RDL'], null, null, null, null, null),
  ('row_erg', 'Row Erg', array['Rower', 'Concept2 Row', 'Rowing Machine'], null, 'distance', 'time', 'none', 'metric'),
  ('run', 'Run', array['Running'], null, 'distance', 'time', 'none', null),
  ('russian_twist', 'Russian Twist', '{}', null, null, null, null, null),
  ('side_plank', 'Side Plank', '{}', null, 'time', null, 'none', null),
  ('single_leg_squat', 'Single Leg Squat', '{}', null, null, null, null, null),
  ('sit_up', 'Sit-Up', array['Sit Up', 'Situp'], null, null, null, null, null),
  ('skater_hop', 'Skater Hop', '{}', null, null, null, null, null),
  ('ski_erg', 'SkiErg', array['Ski Erg'], null, 'distance', 'time', 'none', 'metric'),
  ('skull_crusher', 'Skull Crusher', array['Skullcrusher'], null, null, null, null, null),
  ('sled_push', 'Sled Push', '{}', null, 'distance', null, 'weighted', null),
  ('snatch', 'Snatch', '{}', null, null, null, null, null),
  ('snatch_balance_overhead_squat', 'Snatch Balance + Overhead Squat', '{}', null, null, null, null, null),
  ('snatch_deadlift', 'Snatch Deadlift', '{}', null, null, null, null, null),
  ('snatch_grip_push_press', 'Snatch Grip Push Press', '{}', null, null, null, null, null),
  ('snatch_grip_push_press_overhead_squat', 'Snatch Grip Push Press + Overhead Squat', '{}', null, null, null, null, null),
  ('snatch_overhead_squat', 'Snatch + Overhead Squat', '{}', null, null, null, null, null),
  ('snatch_pull', 'Snatch Pull', '{}', null, null, null, null, null),
  ('sots_press', 'Sots Press', '{}', null, null, null, null, null),
  ('split_jerk', 'Split Jerk', '{}', null, null, null, null, null),
  ('sprints', 'Sprints', array['Sprint'], null, 'distance', 'time', 'none', null),
  ('squat_jump', 'Squat Jump', '{}', null, null, null, null, null),
  ('standing_side_crunch', 'Standing Side Crunch', '{}', null, null, null, null, null),
  ('strict_press', 'Strict Press', '{}', null, null, null, null, null),
  ('suitcase_carry', 'Suitcase Carry', '{}', null, 'distance', null, 'weighted', null),
  ('sumo_deadlift', 'Sumo Deadlift', '{}', null, null, null, null, null),
  ('tall_clean', 'Tall Clean', '{}', null, null, null, null, null),
  ('upright_row', 'Upright Row', '{}', null, null, null, null, null),
  ('walking_lunge', 'Walking Lunge', '{}', null, null, null, null, null)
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
