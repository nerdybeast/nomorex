import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';

/// One Back Squat entry, in kg.
PersonalBest squatEntry(
  String id,
  double kg,
  DateTime date, {
  int reps = 1,
  MaxKind kind = MaxKind.record,
  bool setsCurrentMax = true,
  DateTime? currentMaxOn,
  String? notes,
  String? sourceWorkoutSetId,
  String? sourceWorkoutTitle,
}) =>
    PersonalBest(
      id: id,
      userId: 'u1',
      exerciseId: 'squat',
      exerciseName: 'Back Squat',
      weightKg: kg,
      reps: reps,
      date: date,
      notes: notes,
      updatedAt: date,
      kind: kind,
      setsCurrentMax: setsCurrentMax,
      currentMaxOn: currentMaxOn,
      sourceWorkoutSetId: sourceWorkoutSetId,
      sourceWorkoutTitle: sourceWorkoutTitle,
    );

/// Keeps entries in memory the way the database would, and remembers what it
/// was asked to do.
class FakePersonalBests extends PersonalBestsNotifier {
  FakePersonalBests([List<PersonalBest> entries = const [], this.failAdds = false]) : _entries = [...entries];

  final List<PersonalBest> _entries;
  final bool failAdds;
  final added = <PersonalBest>[];
  final deleted = <String>[];
  final usedAsCurrentMax = <String>[];

  @override
  Future<List<PersonalBest>> build() async => [..._entries];

  @override
  Future<String?> addPr({
    required String exerciseId,
    required double weightKg,
    required int reps,
    required DateTime date,
    String? notes,
    MaxKind kind = MaxKind.record,
    bool setsCurrentMax = true,
    DateTime? currentMaxOn,
    String? sourceWorkoutSetId,
  }) async {
    if (failAdds) throw Exception('offline');
    final now = DateTime.now();
    final entry = PersonalBest(
      id: 'new-${added.length + 1}',
      userId: 'u1',
      exerciseId: exerciseId,
      exerciseName: 'Back Squat',
      weightKg: weightKg,
      reps: reps,
      date: date,
      notes: notes,
      updatedAt: now,
      kind: kind,
      setsCurrentMax: setsCurrentMax,
      currentMaxOn: currentMaxOn,
      sourceWorkoutSetId: sourceWorkoutSetId,
    );
    added.add(entry);
    _entries.add(entry);
    state = AsyncData([..._entries]);
    return entry.id;
  }

  @override
  Future<void> useAsCurrentMax(String id) async => usedAsCurrentMax.add(id);

  @override
  Future<void> deletePrs(List<String> ids) async {
    deleted.addAll(ids);
    _entries.removeWhere((e) => ids.contains(e.id));
    state = AsyncData([..._entries]);
  }
}
