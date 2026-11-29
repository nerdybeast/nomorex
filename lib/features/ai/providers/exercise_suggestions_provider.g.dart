// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'exercise_suggestions_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// On-device exercise suggestions for the picker (Stage 10, #192), run once
/// per picker: the picker watches this for as long as it's open, so typing a
/// search and clearing it doesn't ask again. Empty when no on-device model
/// can run the task.
///
/// [excludedIds] is the exercise ids already in the workout or day, joined
/// with commas, so the family key compares by value.

@ProviderFor(exerciseSuggestions)
final exerciseSuggestionsProvider = ExerciseSuggestionsFamily._();

/// On-device exercise suggestions for the picker (Stage 10, #192), run once
/// per picker: the picker watches this for as long as it's open, so typing a
/// search and clearing it doesn't ask again. Empty when no on-device model
/// can run the task.
///
/// [excludedIds] is the exercise ids already in the workout or day, joined
/// with commas, so the family key compares by value.

final class ExerciseSuggestionsProvider
    extends
        $FunctionalProvider<
          AsyncValue<ExerciseSuggestionsResult>,
          ExerciseSuggestionsResult,
          FutureOr<ExerciseSuggestionsResult>
        >
    with
        $FutureModifier<ExerciseSuggestionsResult>,
        $FutureProvider<ExerciseSuggestionsResult> {
  /// On-device exercise suggestions for the picker (Stage 10, #192), run once
  /// per picker: the picker watches this for as long as it's open, so typing a
  /// search and clearing it doesn't ask again. Empty when no on-device model
  /// can run the task.
  ///
  /// [excludedIds] is the exercise ids already in the workout or day, joined
  /// with commas, so the family key compares by value.
  ExerciseSuggestionsProvider._({
    required ExerciseSuggestionsFamily super.from,
    required ({String noun, String outline, String excludedIds}) super.argument,
  }) : super(
         retry: null,
         name: r'exerciseSuggestionsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$exerciseSuggestionsHash();

  @override
  String toString() {
    return r'exerciseSuggestionsProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<ExerciseSuggestionsResult> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ExerciseSuggestionsResult> create(Ref ref) {
    final argument =
        this.argument as ({String noun, String outline, String excludedIds});
    return exerciseSuggestions(
      ref,
      noun: argument.noun,
      outline: argument.outline,
      excludedIds: argument.excludedIds,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ExerciseSuggestionsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$exerciseSuggestionsHash() =>
    r'd6c28bd9750d46db15785790658d1d5b7978402c';

/// On-device exercise suggestions for the picker (Stage 10, #192), run once
/// per picker: the picker watches this for as long as it's open, so typing a
/// search and clearing it doesn't ask again. Empty when no on-device model
/// can run the task.
///
/// [excludedIds] is the exercise ids already in the workout or day, joined
/// with commas, so the family key compares by value.

final class ExerciseSuggestionsFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<ExerciseSuggestionsResult>,
          ({String noun, String outline, String excludedIds})
        > {
  ExerciseSuggestionsFamily._()
    : super(
        retry: null,
        name: r'exerciseSuggestionsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// On-device exercise suggestions for the picker (Stage 10, #192), run once
  /// per picker: the picker watches this for as long as it's open, so typing a
  /// search and clearing it doesn't ask again. Empty when no on-device model
  /// can run the task.
  ///
  /// [excludedIds] is the exercise ids already in the workout or day, joined
  /// with commas, so the family key compares by value.

  ExerciseSuggestionsProvider call({
    required String noun,
    required String outline,
    required String excludedIds,
  }) => ExerciseSuggestionsProvider._(
    argument: (noun: noun, outline: outline, excludedIds: excludedIds),
    from: this,
  );

  @override
  String toString() => r'exerciseSuggestionsProvider';
}
