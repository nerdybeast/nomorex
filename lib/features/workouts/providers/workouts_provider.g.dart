// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'workouts_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(WorkoutsNotifier)
final workoutsProvider = WorkoutsNotifierProvider._();

final class WorkoutsNotifierProvider
    extends $AsyncNotifierProvider<WorkoutsNotifier, List<Workout>> {
  WorkoutsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workoutsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workoutsNotifierHash();

  @$internal
  @override
  WorkoutsNotifier create() => WorkoutsNotifier();
}

String _$workoutsNotifierHash() => r'43a4f2e005478b5751130c214698d911b5a348d1';

abstract class _$WorkoutsNotifier extends $AsyncNotifier<List<Workout>> {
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

/// Mirrors [WorkoutsNotifier] but surfaces the archived list, so a user can
/// restore a workout or delete it permanently.

@ProviderFor(ArchivedWorkoutsNotifier)
final archivedWorkoutsProvider = ArchivedWorkoutsNotifierProvider._();

/// Mirrors [WorkoutsNotifier] but surfaces the archived list, so a user can
/// restore a workout or delete it permanently.
final class ArchivedWorkoutsNotifierProvider
    extends $AsyncNotifierProvider<ArchivedWorkoutsNotifier, List<Workout>> {
  /// Mirrors [WorkoutsNotifier] but surfaces the archived list, so a user can
  /// restore a workout or delete it permanently.
  ArchivedWorkoutsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'archivedWorkoutsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$archivedWorkoutsNotifierHash();

  @$internal
  @override
  ArchivedWorkoutsNotifier create() => ArchivedWorkoutsNotifier();
}

String _$archivedWorkoutsNotifierHash() =>
    r'e2bb33220c69013dee76944dfe045a34646b2f98';

/// Mirrors [WorkoutsNotifier] but surfaces the archived list, so a user can
/// restore a workout or delete it permanently.

abstract class _$ArchivedWorkoutsNotifier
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

/// "Workout N" where N is one past the highest numbered workout title the
/// user has, across all their workouts (including ones materialized from a
/// program), so a freed-up number can't collide with an existing title.

@ProviderFor(nextWorkoutName)
final nextWorkoutNameProvider = NextWorkoutNameProvider._();

/// "Workout N" where N is one past the highest numbered workout title the
/// user has, across all their workouts (including ones materialized from a
/// program), so a freed-up number can't collide with an existing title.

final class NextWorkoutNameProvider
    extends $FunctionalProvider<AsyncValue<String>, String, FutureOr<String>>
    with $FutureModifier<String>, $FutureProvider<String> {
  /// "Workout N" where N is one past the highest numbered workout title the
  /// user has, across all their workouts (including ones materialized from a
  /// program), so a freed-up number can't collide with an existing title.
  NextWorkoutNameProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'nextWorkoutNameProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$nextWorkoutNameHash();

  @$internal
  @override
  $FutureProviderElement<String> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String> create(Ref ref) {
    return nextWorkoutName(ref);
  }
}

String _$nextWorkoutNameHash() => r'ef567f56405f57ca9383e5836e1dd6cdd19660e6';
