// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'logged_workout_draft_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The draft of one workout, kept while its log or save screen is open. It
/// goes when the lifter leaves, on purpose: an effort answer that outlived the
/// flow would show up as a result if the workout were started normally later.

@ProviderFor(LoggedWorkoutDraftNotifier)
final loggedWorkoutDraftProvider = LoggedWorkoutDraftNotifierFamily._();

/// The draft of one workout, kept while its log or save screen is open. It
/// goes when the lifter leaves, on purpose: an effort answer that outlived the
/// flow would show up as a result if the workout were started normally later.
final class LoggedWorkoutDraftNotifierProvider
    extends $NotifierProvider<LoggedWorkoutDraftNotifier, LoggedWorkoutDraft> {
  /// The draft of one workout, kept while its log or save screen is open. It
  /// goes when the lifter leaves, on purpose: an effort answer that outlived the
  /// flow would show up as a result if the workout were started normally later.
  LoggedWorkoutDraftNotifierProvider._({
    required LoggedWorkoutDraftNotifierFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'loggedWorkoutDraftProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$loggedWorkoutDraftNotifierHash();

  @override
  String toString() {
    return r'loggedWorkoutDraftProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  LoggedWorkoutDraftNotifier create() => LoggedWorkoutDraftNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LoggedWorkoutDraft value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LoggedWorkoutDraft>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is LoggedWorkoutDraftNotifierProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$loggedWorkoutDraftNotifierHash() =>
    r'2602aca57a9c47432ed5e7e05531df50a0a41b4f';

/// The draft of one workout, kept while its log or save screen is open. It
/// goes when the lifter leaves, on purpose: an effort answer that outlived the
/// flow would show up as a result if the workout were started normally later.

final class LoggedWorkoutDraftNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          LoggedWorkoutDraftNotifier,
          LoggedWorkoutDraft,
          LoggedWorkoutDraft,
          LoggedWorkoutDraft,
          String
        > {
  LoggedWorkoutDraftNotifierFamily._()
    : super(
        retry: null,
        name: r'loggedWorkoutDraftProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The draft of one workout, kept while its log or save screen is open. It
  /// goes when the lifter leaves, on purpose: an effort answer that outlived the
  /// flow would show up as a result if the workout were started normally later.

  LoggedWorkoutDraftNotifierProvider call(String workoutId) =>
      LoggedWorkoutDraftNotifierProvider._(argument: workoutId, from: this);

  @override
  String toString() => r'loggedWorkoutDraftProvider';
}

/// The draft of one workout, kept while its log or save screen is open. It
/// goes when the lifter leaves, on purpose: an effort answer that outlived the
/// flow would show up as a result if the workout were started normally later.

abstract class _$LoggedWorkoutDraftNotifier
    extends $Notifier<LoggedWorkoutDraft> {
  late final _$args = ref.$arg as String;
  String get workoutId => _$args;

  LoggedWorkoutDraft build(String workoutId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<LoggedWorkoutDraft, LoggedWorkoutDraft>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<LoggedWorkoutDraft, LoggedWorkoutDraft>,
              LoggedWorkoutDraft,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
