import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:collection/collection.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/models/set_type.dart';
import '../models/program.dart';
import '../models/program_day.dart';
import '../utils/parsed_program_set.dart';
import '../../workouts/utils/parsed_set.dart' show AbsoluteSetBatch;
import '../../auth/providers/auth_provider.dart';
import 'programs_provider.dart';

part 'program_detail_provider.g.dart';

@Riverpod(keepAlive: true)
class ProgramDetailNotifier extends _$ProgramDetailNotifier {
  SupabaseClient get _db => Supabase.instance.client;
  String get _userId => _db.auth.currentUser!.id;

  /// A day with everything in it.
  static const _daySelect = '*, program_sessions(*, program_exercises('
      '*, exercises(name, distance_unit), program_sets(*, exercises(name))))';

  /// The latest reload of each day, so that when two overlap an older reply
  /// can't replace a newer one.
  final _dayReloads = <String, int>{};

  @override
  Future<Program> build(String programId) async {
    ref.watch(authStateProvider);
    final data = await _db
        .from('programs')
        .select('*, program_weeks(*, program_days($_daySelect))')
        .eq('id', programId)
        .single();
    return Program.fromJson(data);
  }

  Future<void> _refresh() async {
    ref.invalidateSelf();
    await future;
  }

  /// Re-reads one day after a change inside it, rather than the whole
  /// program: a 12-week program is most of a megabyte, and the editors save
  /// after every change. Anything that adds, removes or moves days or weeks
  /// takes [_refresh], since it can renumber the others.
  Future<void> _refreshDay(String dayId) async {
    final reload = _dayReloads[dayId] = (_dayReloads[dayId] ?? 0) + 1;
    final row = await _db.from('program_days').select(_daySelect).eq('id', dayId).single();
    if (_dayReloads[dayId] != reload) return;
    await _patch((p) => p.withDayFromJson(row));
  }

  /// Shows a change that's already saved, without reloading the program.
  Future<void> _patch(Program Function(Program program) change) async {
    final program = state.value;
    // A reload already on its way may have read the program before the change.
    if (program == null || state.isLoading) return _refresh();
    state = AsyncData(change(program));
  }

  /// The day holding whatever [test] matches.
  Future<String> _dayWhere(bool Function(ProgramDay day) test) async =>
      (await future).weeks.expand((w) => w.days).firstWhere(test).id;

  Future<String> _dayOfSession(String id) => _dayWhere((d) => d.sessions.any((s) => s.id == id));
  Future<String> _dayOfExercise(String id) => _dayWhere((d) => d.exercises.any((e) => e.id == id));
  Future<String> _dayOfSet(String id) => _dayWhere((d) => d.exercises.any((e) => e.sets.any((s) => s.id == id)));

  // ---- Weeks ----

  /// Adds a week after the last one, holding `kMaxDaysPerWeek` rest days
  /// titled Day 1 to Day 7 (`add_program_week`). A rest day becomes a
  /// training day when an exercise is added to it ([addExercise]). Returns
  /// the new week's id.
  Future<String> addWeek() async {
    final id = await _db.rpc('add_program_week', params: {'p_program_id': programId}) as String;
    await _refresh();
    return id;
  }

  Future<void> removeWeek(String weekId) async {
    await _db.from('program_weeks').delete().eq('id', weekId);
    await _refresh();
  }

  Future<void> updateWeekMeta(String weekId, {String? label, String? notes}) async {
    await _db.from('program_weeks').update({
      'label': (label != null && label.isEmpty) ? null : label,
      'notes': (notes != null && notes.isEmpty) ? null : notes,
    }).eq('id', weekId);
    await _patch((p) => p.withWeekText(weekId, label: label, notes: notes));
  }

  /// Puts the program's weeks in [orderedWeekIds] order (every week, once).
  /// Their days move with them: `reorder_program_weeks` renumbers the weeks
  /// and hands the days their global positions in the new week order in one
  /// transaction, so the schedule `start_program` lays out follows the weeks.
  Future<void> reorderWeeks(List<String> orderedWeekIds) async {
    await _db.rpc('reorder_program_weeks', params: {'p_program_id': programId, 'p_week_ids': orderedWeekIds});
    await _refresh();
  }

  /// Inserts a copy of the week right after it, with its days, exercises
  /// and sets; later weeks move up one. Returns the new week's id.
  Future<String> duplicateWeek(String weekId) async {
    final id = await _db.rpc('duplicate_program_week', params: {'p_week_id': weekId}) as String;
    await _refresh();
    return id;
  }

  // ---- Days ----

  /// Appends a copy of the day, with its exercises and sets, to the end of
  /// each of [weekIds] (its own week included, which duplicates it). Returns
  /// the new days' ids in the same order.
  Future<List<String>> copyDay(String dayId, List<String> weekIds) async {
    final ids = await _db.rpc('copy_program_day', params: {'p_day_id': dayId, 'p_week_ids': weekIds}) as List;
    await _refresh();
    return ids.cast<String>();
  }

  /// A copy of the day at the end of its own week. Returns the copy's id.
  Future<String> duplicateDay(String dayId) async {
    final current = await future;
    final week = current.weeks.firstWhere((w) => w.days.any((d) => d.id == dayId));
    return (await copyDay(dayId, [week.id])).single;
  }

  /// Adds a day at the end of a week that has fewer than `kMaxDaysPerWeek`
  /// (`add_program_day`; the database refuses a full week with `week_full`).
  /// Returns the new day's id.
  Future<String> addDay(String weekId, {required String title, bool isRestDay = false}) async {
    final id = await _db.rpc('add_program_day', params: {
      'p_week_id': weekId,
      'p_title': title,
      'p_is_rest_day': isRestDay,
    }) as String;
    await _refresh();
    return id;
  }

  Future<void> removeDay(String dayId) async {
    await _db.from('program_days').delete().eq('id', dayId);
    await _refresh();
  }

  Future<void> updateDayMeta(
    String dayId, {
    String? title,
    bool? isRestDay,
    String? notes,
  }) async {
    final values = <String, dynamic>{};
    if (title != null) values['title'] = title;
    if (isRestDay != null) values['is_rest_day'] = isRestDay;
    if (notes != null) values['notes'] = notes.isEmpty ? null : notes;
    if (values.isEmpty) return;
    await _db.from('program_days').update(values).eq('id', dayId);
    await _refreshDay(dayId);
  }

  /// A two-phase (negative, then final) update, for the unique(program_id, position)
  /// constraint on program_days. Only reorders within the set of ids passed in
  /// (typically a single week's days); day_number is left untouched since it's
  /// not unique and isn't display-order-derived.
  Future<void> reorderDays(List<String> orderedDayIds) async {
    final current = await future;
    final allDays = current.weeks.expand((w) => w.days).toList();
    final positions = (orderedDayIds
            .map((id) => allDays.firstWhere((d) => d.id == id).position)
            .toList()
          ..sort());
    for (var i = 0; i < orderedDayIds.length; i++) {
      await _db.from('program_days').update({'position': -(i + 1)}).eq('id', orderedDayIds[i]);
    }
    for (var i = 0; i < orderedDayIds.length; i++) {
      await _db.from('program_days').update({'position': positions[i]}).eq('id', orderedDayIds[i]);
    }
    await _refresh();
  }

  // ---- Sessions ----

  /// Adds a session at the end of a day, up to `kMaxSessionsPerDay`
  /// (`add_program_session`; the database refuses a 4th with `day_full`).
  /// Returns the new session's id.
  Future<String> addSession(String dayId, {String? title}) async {
    final id = await _db.rpc('add_program_session', params: {'p_day_id': dayId, 'p_title': title}) as String;
    await _refreshDay(dayId);
    return id;
  }

  /// A copy of the session, with its exercises and sets, right after it.
  /// Returns the copy's id.
  Future<String> duplicateSession(String sessionId) async {
    final dayId = await _dayOfSession(sessionId);
    final id = await _db.rpc('duplicate_program_session', params: {'p_session_id': sessionId}) as String;
    await _refreshDay(dayId);
    return id;
  }

  /// Deletes a session with its exercises and sets. The editors never offer
  /// it on a day's last session.
  Future<void> removeSession(String sessionId) async {
    final dayId = await _dayOfSession(sessionId);
    await _db.from('program_sessions').delete().eq('id', sessionId);
    await _refreshDay(dayId);
  }

  /// An empty [title] or [notes] clears it.
  Future<void> updateSessionMeta(String sessionId, {String? title, String? notes}) async {
    final values = <String, dynamic>{};
    if (title != null) values['title'] = title.trim().isEmpty ? null : title.trim();
    if (notes != null) values['notes'] = notes.trim().isEmpty ? null : notes;
    if (values.isEmpty) return;
    final dayId = await _dayOfSession(sessionId);
    await _db.from('program_sessions').update(values).eq('id', sessionId);
    await _refreshDay(dayId);
  }

  /// Puts a day's sessions in [orderedSessionIds] order (every one, once).
  Future<void> reorderSessions(String dayId, List<String> orderedSessionIds) async {
    await _db.rpc('reorder_program_sessions', params: {'p_day_id': dayId, 'p_session_ids': orderedSessionIds});
    await _refreshDay(dayId);
  }

  // ---- Exercises ----

  /// Adds an exercise to the end of a session: [sessionId], or else the
  /// day's first one (created if the day has none). A rest day becomes a
  /// training day first: a new week's days start as rest days, and
  /// `start_program` skips a rest day's exercises.
  Future<void> addExercise(String dayId, String exerciseId, {String? sessionId}) async {
    final current = await future;
    final day = current.weeks.expand((w) => w.days).firstWhere((d) => d.id == dayId);
    if (day.isRestDay) {
      await _db.from('program_days').update({'is_rest_day': false}).eq('id', dayId);
    }
    final session = sessionId == null
        ? day.sessions.firstOrNull
        : day.sessions.firstWhere((s) => s.id == sessionId);
    final targetId = session?.id ?? await _db.rpc('add_program_session', params: {'p_day_id': dayId}) as String;
    // max + 1, not a count: a count collides after a mid-list delete.
    final exercises = session?.exercises ?? const [];
    final nextPos = exercises.isEmpty ? 0 : exercises.map((e) => e.position).reduce((a, b) => a > b ? a : b) + 1;
    await _db.from('program_exercises').insert({
      'program_day_id': dayId,
      'program_session_id': targetId,
      'user_id': _userId,
      'exercise_id': exerciseId,
      'position': nextPos,
    });
    await _refreshDay(dayId);
  }

  Future<void> removeExercise(String programExerciseId) async {
    final dayId = await _dayOfExercise(programExerciseId);
    await _db.from('program_exercises').delete().eq('id', programExerciseId);
    await _refreshDay(dayId);
  }

  Future<void> updateExerciseNotes(String programExerciseId, String? notes) async {
    final dayId = await _dayOfExercise(programExerciseId);
    await _db
        .from('program_exercises')
        .update({'notes': (notes != null && notes.isEmpty) ? null : notes})
        .eq('id', programExerciseId);
    await _refreshDay(dayId);
  }

  /// Reassigns the position values `program_exercises` already held by
  /// [orderedExerciseIds] (all within one session of [dayId]) in the new
  /// order. `program_exercises.position` has no unique constraint, so —
  /// unlike [reorderWeeks]/[reorderDays] — a single sequential pass is safe.
  Future<void> reorderExercises({
    required String dayId,
    required List<String> orderedExerciseIds,
  }) async {
    final current = await future;
    final day = current.weeks.expand((w) => w.days).firstWhere((d) => d.id == dayId);
    final exercises = day.exercises;
    final positions = (orderedExerciseIds
            .map((id) => exercises.firstWhere((e) => e.id == id).position)
            .toList()
          ..sort());
    for (var i = 0; i < orderedExerciseIds.length; i++) {
      await _db
          .from('program_exercises')
          .update({'position': positions[i]}).eq('id', orderedExerciseIds[i]);
    }
    await _refreshDay(dayId);
  }

  /// Same idea for a single exercise's sets.
  Future<void> reorderSets(String programExerciseId, List<String> orderedSetIds) async {
    final current = await future;
    final ex = current.weeks
        .expand((w) => w.days)
        .expand((d) => d.exercises)
        .firstWhere((e) => e.id == programExerciseId);
    final positions = (orderedSetIds
            .map((id) => ex.sets.firstWhere((s) => s.id == id).position)
            .toList()
          ..sort());
    final dayId = await _dayOfExercise(programExerciseId);
    for (var i = 0; i < orderedSetIds.length; i++) {
      await _db.from('program_sets').update({'position': positions[i]}).eq('id', orderedSetIds[i]);
    }
    await _refreshDay(dayId);
  }

  // ---- Sets ----

  /// Moves just-added [newIds], all of [type], to the end of their type's run
  /// (warm-ups before working sets before cool-downs), so a warm-up added
  /// after the working sets lands above them instead of at the bottom. Within
  /// a type, order stays the lifter's. A no-op when they're already there.
  Future<void> _placeByType(String exerciseId, List<String> newIds, SetType type) async {
    if (newIds.isEmpty) return;
    final current = await future;
    final ex = current.weeks.expand((w) => w.days).expand((d) => d.exercises).firstWhere((e) => e.id == exerciseId);
    final sorted = [...ex.sets]..sort((a, b) => a.position.compareTo(b.position));
    final order = placeByType(sorted, idOf: (s) => s.id, typeOf: (s) => s.setType, newIds: newIds, type: type);
    if (const ListEquality<String>().equals(order, [for (final s in sorted) s.id])) return;
    await reorderSets(exerciseId, order);
  }

  Future<void> addPercentageSets(
    String programExerciseId,
    List<ParsedProgramSet> parsed,
  ) async {
    if (parsed.isEmpty) return;
    final current = await future;
    final ex = current.weeks
        .expand((w) => w.days)
        .expand((d) => d.exercises)
        .firstWhere((e) => e.id == programExerciseId);
    var pos = ex.sets.isEmpty
        ? 0
        : ex.sets.map((s) => s.position).reduce((a, b) => a > b ? a : b) + 1;
    final dayId = await _dayOfExercise(programExerciseId);
    final inserted = await _db.from('program_sets').insert([
      for (final p in parsed)
        {
          'program_exercise_id': programExerciseId,
          'user_id': _userId,
          'position': pos++,
          ...p.prescription(),
        },
    ]).select('id');
    await _refreshDay(dayId);
    await _placeByType(programExerciseId, [for (final row in inserted) row['id'] as String], parsed.first.setType);
  }

  Future<void> addAbsoluteSets(String programExerciseId, AbsoluteSetBatch batch) async {
    if (batch.sets <= 0) return;
    final current = await future;
    final ex = current.weeks
        .expand((w) => w.days)
        .expand((d) => d.exercises)
        .firstWhere((e) => e.id == programExerciseId);
    var pos = ex.sets.isEmpty
        ? 0
        : ex.sets.map((s) => s.position).reduce((a, b) => a > b ? a : b) + 1;
    final dayId = await _dayOfExercise(programExerciseId);
    final inserted = await _db.from('program_sets').insert([
      for (var i = 0; i < batch.sets; i++)
        {
          'program_exercise_id': programExerciseId,
          'user_id': _userId,
          'position': pos++,
          ...batch.prescription(),
        },
    ]).select('id');
    await _refreshDay(dayId);
    await _placeByType(programExerciseId, [for (final row in inserted) row['id'] as String], batch.setType);
  }

  Future<void> deleteSet(String setId) async {
    final dayId = await _dayOfSet(setId);
    await _db.from('program_sets').delete().eq('id', setId);
    await _refreshDay(dayId);
  }


  /// Replaces a run of identical consecutive sets ([setIds], all of one
  /// exercise) with [count] sets of [prescription], in the same place. A
  /// count of 0 removes the group. [prescription] uses the column names
  /// (`target_reps`, `weight_mode`, `absolute_weight_kg` in kg, …); see
  /// `replace_program_set_group`.
  Future<void> replaceSetGroup(List<String> setIds, int count, Map<String, Object?> prescription) async {
    final dayId = await _dayOfSet(setIds.first);
    await _db.rpc('replace_program_set_group', params: {
      'p_set_ids': setIds,
      'p_count': count,
      'p_set': prescription,
    });
    await _refreshDay(dayId);
  }

  // ---- Program meta ----

  Future<void> updateProgramMeta({String? name, String? description}) async {
    final values = <String, dynamic>{};
    if (name != null && name.isNotEmpty) values['name'] = name;
    if (description != null) values['description'] = description.isEmpty ? null : description;
    if (values.isEmpty) return;
    final row = await _db.from('programs').update(values).eq('id', programId).select().single();
    ref.invalidate(programsProvider);
    await _patch((p) => Program.fromJson(row).withWeeks(p.weeks));
  }

  Future<void> updateVisibility(bool isPublic) async {
    final row = await _db.from('programs').update({'is_public': isPublic}).eq('id', programId).select().single();
    await _patch((p) => Program.fromJson(row).withWeeks(p.weeks));
  }
}
