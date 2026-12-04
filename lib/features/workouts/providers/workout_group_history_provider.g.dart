// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'workout_group_history_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether this workout-group has at least one finished completion —
/// derived from [finishedWorkoutsProvider]'s already-loaded list, mirroring
/// [prHistoryProvider]'s pattern. Drives whether a not-started workout's
/// detail screen offers "Do This Workout Again" instead of plain
/// "Start Workout".

@ProviderFor(groupHasFinishedHistory)
final groupHasFinishedHistoryProvider = GroupHasFinishedHistoryFamily._();

/// Whether this workout-group has at least one finished completion —
/// derived from [finishedWorkoutsProvider]'s already-loaded list, mirroring
/// [prHistoryProvider]'s pattern. Drives whether a not-started workout's
/// detail screen offers "Do This Workout Again" instead of plain
/// "Start Workout".

final class GroupHasFinishedHistoryProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether this workout-group has at least one finished completion —
  /// derived from [finishedWorkoutsProvider]'s already-loaded list, mirroring
  /// [prHistoryProvider]'s pattern. Drives whether a not-started workout's
  /// detail screen offers "Do This Workout Again" instead of plain
  /// "Start Workout".
  GroupHasFinishedHistoryProvider._({
    required GroupHasFinishedHistoryFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'groupHasFinishedHistoryProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$groupHasFinishedHistoryHash();

  @override
  String toString() {
    return r'groupHasFinishedHistoryProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as String;
    return groupHasFinishedHistory(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is GroupHasFinishedHistoryProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$groupHasFinishedHistoryHash() =>
    r'b84990531004f0612d5ac928383a5b994f2f1a80';

/// Whether this workout-group has at least one finished completion —
/// derived from [finishedWorkoutsProvider]'s already-loaded list, mirroring
/// [prHistoryProvider]'s pattern. Drives whether a not-started workout's
/// detail screen offers "Do This Workout Again" instead of plain
/// "Start Workout".

final class GroupHasFinishedHistoryFamily extends $Family
    with $FunctionalFamilyOverride<bool, String> {
  GroupHasFinishedHistoryFamily._()
    : super(
        retry: null,
        name: r'groupHasFinishedHistoryProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether this workout-group has at least one finished completion —
  /// derived from [finishedWorkoutsProvider]'s already-loaded list, mirroring
  /// [prHistoryProvider]'s pattern. Drives whether a not-started workout's
  /// detail screen offers "Do This Workout Again" instead of plain
  /// "Start Workout".

  GroupHasFinishedHistoryProvider call(String groupId) =>
      GroupHasFinishedHistoryProvider._(argument: groupId, from: this);

  @override
  String toString() => r'groupHasFinishedHistoryProvider';
}

/// The most recent finished session of this workout-group other than
/// [workoutId]: what a repeated workout compares itself with ("+10 kg since
/// Dec 2"). From [finishedWorkoutsProvider], which is newest first.

@ProviderFor(lastFinishedSession)
final lastFinishedSessionProvider = LastFinishedSessionFamily._();

/// The most recent finished session of this workout-group other than
/// [workoutId]: what a repeated workout compares itself with ("+10 kg since
/// Dec 2"). From [finishedWorkoutsProvider], which is newest first.

final class LastFinishedSessionProvider
    extends $FunctionalProvider<Workout?, Workout?, Workout?>
    with $Provider<Workout?> {
  /// The most recent finished session of this workout-group other than
  /// [workoutId]: what a repeated workout compares itself with ("+10 kg since
  /// Dec 2"). From [finishedWorkoutsProvider], which is newest first.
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
  $ProviderElement<Workout?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Workout? create(Ref ref) {
    final argument = this.argument as (String, String);
    return lastFinishedSession(ref, argument.$1, argument.$2);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Workout? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Workout?>(value),
    );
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
    r'6b31b7d420b9383c5c25ef3b57a45900c4ab1482';

/// The most recent finished session of this workout-group other than
/// [workoutId]: what a repeated workout compares itself with ("+10 kg since
/// Dec 2"). From [finishedWorkoutsProvider], which is newest first.

final class LastFinishedSessionFamily extends $Family
    with $FunctionalFamilyOverride<Workout?, (String, String)> {
  LastFinishedSessionFamily._()
    : super(
        retry: null,
        name: r'lastFinishedSessionProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The most recent finished session of this workout-group other than
  /// [workoutId]: what a repeated workout compares itself with ("+10 kg since
  /// Dec 2"). From [finishedWorkoutsProvider], which is newest first.

  LastFinishedSessionProvider call(String groupId, String workoutId) =>
      LastFinishedSessionProvider._(argument: (groupId, workoutId), from: this);

  @override
  String toString() => r'lastFinishedSessionProvider';
}
