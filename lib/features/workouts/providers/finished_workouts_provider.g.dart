// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finished_workouts_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The latest finished workouts, for Home: no exercises, just what each was
/// and which program it came from.

@ProviderFor(RecentWorkoutsNotifier)
final recentWorkoutsProvider = RecentWorkoutsNotifierProvider._();

/// The latest finished workouts, for Home: no exercises, just what each was
/// and which program it came from.
final class RecentWorkoutsNotifierProvider
    extends $AsyncNotifierProvider<RecentWorkoutsNotifier, List<Workout>> {
  /// The latest finished workouts, for Home: no exercises, just what each was
  /// and which program it came from.
  RecentWorkoutsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recentWorkoutsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recentWorkoutsNotifierHash();

  @$internal
  @override
  RecentWorkoutsNotifier create() => RecentWorkoutsNotifier();
}

String _$recentWorkoutsNotifierHash() =>
    r'836477866e1f994dc1f8930ab61f487494e22ad2';

/// The latest finished workouts, for Home: no exercises, just what each was
/// and which program it came from.

abstract class _$RecentWorkoutsNotifier extends $AsyncNotifier<List<Workout>> {
  FutureOr<List<Workout>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<Workout>>, List<Workout>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<Workout>>, List<Workout>>,
              AsyncValue<List<Workout>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Workout history, newest first, a page at a time: every finished workout,
/// or one workout's sessions with [groupId]. With sets, so each tile can show
/// its session's totals and maxes.

@ProviderFor(WorkoutHistoryNotifier)
final workoutHistoryProvider = WorkoutHistoryNotifierFamily._();

/// Workout history, newest first, a page at a time: every finished workout,
/// or one workout's sessions with [groupId]. With sets, so each tile can show
/// its session's totals and maxes.
final class WorkoutHistoryNotifierProvider
    extends
        $AsyncNotifierProvider<WorkoutHistoryNotifier, CommunityPage<Workout>> {
  /// Workout history, newest first, a page at a time: every finished workout,
  /// or one workout's sessions with [groupId]. With sets, so each tile can show
  /// its session's totals and maxes.
  WorkoutHistoryNotifierProvider._({
    required WorkoutHistoryNotifierFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'workoutHistoryProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$workoutHistoryNotifierHash();

  @override
  String toString() {
    return r'workoutHistoryProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  WorkoutHistoryNotifier create() => WorkoutHistoryNotifier();

  @override
  bool operator ==(Object other) {
    return other is WorkoutHistoryNotifierProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$workoutHistoryNotifierHash() =>
    r'f62208b59a93ad028883f39bcbb88f8850dd7912';

/// Workout history, newest first, a page at a time: every finished workout,
/// or one workout's sessions with [groupId]. With sets, so each tile can show
/// its session's totals and maxes.

final class WorkoutHistoryNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          WorkoutHistoryNotifier,
          AsyncValue<CommunityPage<Workout>>,
          CommunityPage<Workout>,
          FutureOr<CommunityPage<Workout>>,
          String?
        > {
  WorkoutHistoryNotifierFamily._()
    : super(
        retry: null,
        name: r'workoutHistoryProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Workout history, newest first, a page at a time: every finished workout,
  /// or one workout's sessions with [groupId]. With sets, so each tile can show
  /// its session's totals and maxes.

  WorkoutHistoryNotifierProvider call(String? groupId) =>
      WorkoutHistoryNotifierProvider._(argument: groupId, from: this);

  @override
  String toString() => r'workoutHistoryProvider';
}

/// Workout history, newest first, a page at a time: every finished workout,
/// or one workout's sessions with [groupId]. With sets, so each tile can show
/// its session's totals and maxes.

abstract class _$WorkoutHistoryNotifier
    extends $AsyncNotifier<CommunityPage<Workout>> {
  late final _$args = ref.$arg as String?;
  String? get groupId => _$args;

  FutureOr<CommunityPage<Workout>> build(String? groupId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<CommunityPage<Workout>>, CommunityPage<Workout>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<CommunityPage<Workout>>,
                CommunityPage<Workout>
              >,
              AsyncValue<CommunityPage<Workout>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// The finished workouts that can say something about a current max: the last
/// [kMaxEvidenceWindow], newest first, with only their done sets and only the
/// columns the max suggestions and a run's max prompt read. Not for showing a
/// workout: skipped sets and prescriptions are missing.

@ProviderFor(MaxEvidenceWorkoutsNotifier)
final maxEvidenceWorkoutsProvider = MaxEvidenceWorkoutsNotifierProvider._();

/// The finished workouts that can say something about a current max: the last
/// [kMaxEvidenceWindow], newest first, with only their done sets and only the
/// columns the max suggestions and a run's max prompt read. Not for showing a
/// workout: skipped sets and prescriptions are missing.
final class MaxEvidenceWorkoutsNotifierProvider
    extends $AsyncNotifierProvider<MaxEvidenceWorkoutsNotifier, List<Workout>> {
  /// The finished workouts that can say something about a current max: the last
  /// [kMaxEvidenceWindow], newest first, with only their done sets and only the
  /// columns the max suggestions and a run's max prompt read. Not for showing a
  /// workout: skipped sets and prescriptions are missing.
  MaxEvidenceWorkoutsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'maxEvidenceWorkoutsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$maxEvidenceWorkoutsNotifierHash();

  @$internal
  @override
  MaxEvidenceWorkoutsNotifier create() => MaxEvidenceWorkoutsNotifier();
}

String _$maxEvidenceWorkoutsNotifierHash() =>
    r'357d9a66cb902ca8dd6532e27bdd0348716fa9cf';

/// The finished workouts that can say something about a current max: the last
/// [kMaxEvidenceWindow], newest first, with only their done sets and only the
/// columns the max suggestions and a run's max prompt read. Not for showing a
/// workout: skipped sets and prescriptions are missing.

abstract class _$MaxEvidenceWorkoutsNotifier
    extends $AsyncNotifier<List<Workout>> {
  FutureOr<List<Workout>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<Workout>>, List<Workout>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<Workout>>, List<Workout>>,
              AsyncValue<List<Workout>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The latest finished session of a workout's group other than [workoutId]:
/// whether it's been done before, and what a repeat compares itself with
/// ("+10 kg since Dec 2"). Null when there's none.

@ProviderFor(lastFinishedSession)
final lastFinishedSessionProvider = LastFinishedSessionFamily._();

/// The latest finished session of a workout's group other than [workoutId]:
/// whether it's been done before, and what a repeat compares itself with
/// ("+10 kg since Dec 2"). Null when there's none.

final class LastFinishedSessionProvider
    extends
        $FunctionalProvider<AsyncValue<Workout?>, Workout?, FutureOr<Workout?>>
    with $FutureModifier<Workout?>, $FutureProvider<Workout?> {
  /// The latest finished session of a workout's group other than [workoutId]:
  /// whether it's been done before, and what a repeat compares itself with
  /// ("+10 kg since Dec 2"). Null when there's none.
  LastFinishedSessionProvider._({
    required LastFinishedSessionFamily super.from,
    required (String, String) super.argument,
  }) : super(
         retry: null,
         name: r'lastFinishedSessionProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$lastFinishedSessionHash();

  @override
  String toString() {
    return r'lastFinishedSessionProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<Workout?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<Workout?> create(Ref ref) {
    final argument = this.argument as (String, String);
    return lastFinishedSession(ref, argument.$1, argument.$2);
  }

  @override
  bool operator ==(Object other) {
    return other is LastFinishedSessionProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$lastFinishedSessionHash() =>
    r'43892c12222b8f807de4e64ab4fbbf5f66af73d4';

/// The latest finished session of a workout's group other than [workoutId]:
/// whether it's been done before, and what a repeat compares itself with
/// ("+10 kg since Dec 2"). Null when there's none.

final class LastFinishedSessionFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<Workout?>, (String, String)> {
  LastFinishedSessionFamily._()
    : super(
        retry: null,
        name: r'lastFinishedSessionProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The latest finished session of a workout's group other than [workoutId]:
  /// whether it's been done before, and what a repeat compares itself with
  /// ("+10 kg since Dec 2"). Null when there's none.

  LastFinishedSessionProvider call(String groupId, String workoutId) =>
      LastFinishedSessionProvider._(argument: (groupId, workoutId), from: this);

  @override
  String toString() => r'lastFinishedSessionProvider';
}

/// How long the lifter usually trains ([usualWorkoutLength]), or null with
/// nothing to go by.

@ProviderFor(usualLength)
final usualLengthProvider = UsualLengthProvider._();

/// How long the lifter usually trains ([usualWorkoutLength]), or null with
/// nothing to go by.

final class UsualLengthProvider
    extends
        $FunctionalProvider<
          AsyncValue<Duration?>,
          Duration?,
          FutureOr<Duration?>
        >
    with $FutureModifier<Duration?>, $FutureProvider<Duration?> {
  /// How long the lifter usually trains ([usualWorkoutLength]), or null with
  /// nothing to go by.
  UsualLengthProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'usualLengthProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$usualLengthHash();

  @$internal
  @override
  $FutureProviderElement<Duration?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<Duration?> create(Ref ref) {
    return usualLength(ref);
  }
}

String _$usualLengthHash() => r'19451ebceae731fec0a66915b4703511d2f26e96';

/// The heaviest set ever finished at each rep count, for the lifts in
/// [workoutId]: what "your best set of 3 yet" has to beat. Worked out by the
/// database (`best_weights_by_reps`), since it covers all of history.

@ProviderFor(repBests)
final repBestsProvider = RepBestsFamily._();

/// The heaviest set ever finished at each rep count, for the lifts in
/// [workoutId]: what "your best set of 3 yet" has to beat. Worked out by the
/// database (`best_weights_by_reps`), since it covers all of history.

final class RepBestsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<RepBest>>,
          List<RepBest>,
          FutureOr<List<RepBest>>
        >
    with $FutureModifier<List<RepBest>>, $FutureProvider<List<RepBest>> {
  /// The heaviest set ever finished at each rep count, for the lifts in
  /// [workoutId]: what "your best set of 3 yet" has to beat. Worked out by the
  /// database (`best_weights_by_reps`), since it covers all of history.
  RepBestsProvider._({
    required RepBestsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'repBestsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$repBestsHash();

  @override
  String toString() {
    return r'repBestsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<RepBest>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<RepBest>> create(Ref ref) {
    final argument = this.argument as String;
    return repBests(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is RepBestsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$repBestsHash() => r'18a0feac33e4f45d13f9a96fec73ee565fba6dd7';

/// The heaviest set ever finished at each rep count, for the lifts in
/// [workoutId]: what "your best set of 3 yet" has to beat. Worked out by the
/// database (`best_weights_by_reps`), since it covers all of history.

final class RepBestsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<RepBest>>, String> {
  RepBestsFamily._()
    : super(
        retry: null,
        name: r'repBestsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The heaviest set ever finished at each rep count, for the lifts in
  /// [workoutId]: what "your best set of 3 yet" has to beat. Worked out by the
  /// database (`best_weights_by_reps`), since it covers all of history.

  RepBestsProvider call(String workoutId) =>
      RepBestsProvider._(argument: workoutId, from: this);

  @override
  String toString() => r'repBestsProvider';
}

/// The current maxes a program run's finished sessions used ([runMaxes]),
/// for Program history. Reads only the percentage sets, which are the only
/// ones with a max stored.

@ProviderFor(programRunMaxes)
final programRunMaxesProvider = ProgramRunMaxesFamily._();

/// The current maxes a program run's finished sessions used ([runMaxes]),
/// for Program history. Reads only the percentage sets, which are the only
/// ones with a max stored.

final class ProgramRunMaxesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<RunMax>>,
          List<RunMax>,
          FutureOr<List<RunMax>>
        >
    with $FutureModifier<List<RunMax>>, $FutureProvider<List<RunMax>> {
  /// The current maxes a program run's finished sessions used ([runMaxes]),
  /// for Program history. Reads only the percentage sets, which are the only
  /// ones with a max stored.
  ProgramRunMaxesProvider._({
    required ProgramRunMaxesFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'programRunMaxesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$programRunMaxesHash();

  @override
  String toString() {
    return r'programRunMaxesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<RunMax>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<RunMax>> create(Ref ref) {
    final argument = this.argument as String;
    return programRunMaxes(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ProgramRunMaxesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$programRunMaxesHash() => r'64d113af241fd6dea6961a02806129120c511ed4';

/// The current maxes a program run's finished sessions used ([runMaxes]),
/// for Program history. Reads only the percentage sets, which are the only
/// ones with a max stored.

final class ProgramRunMaxesFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<RunMax>>, String> {
  ProgramRunMaxesFamily._()
    : super(
        retry: null,
        name: r'programRunMaxesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The current maxes a program run's finished sessions used ([runMaxes]),
  /// for Program history. Reads only the percentage sets, which are the only
  /// ones with a max stored.

  ProgramRunMaxesProvider call(String instanceId) =>
      ProgramRunMaxesProvider._(argument: instanceId, from: this);

  @override
  String toString() => r'programRunMaxesProvider';
}
