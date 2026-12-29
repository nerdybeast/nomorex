// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ai_models_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The models the signed-in lifter may use (`ai_models`, whose policy hides
/// the ones that are off or still in testing). When it can't be read, the last
/// list saved on this device, then the built-in names: never an error, so
/// imports keep working. Re-read when AI assistant and Import open
/// ([refreshAiModels]).

@ProviderFor(AiModelsNotifier)
final aiModelsProvider = AiModelsNotifierProvider._();

/// The models the signed-in lifter may use (`ai_models`, whose policy hides
/// the ones that are off or still in testing). When it can't be read, the last
/// list saved on this device, then the built-in names: never an error, so
/// imports keep working. Re-read when AI assistant and Import open
/// ([refreshAiModels]).
final class AiModelsNotifierProvider
    extends $AsyncNotifierProvider<AiModelsNotifier, AiModelCatalog> {
  /// The models the signed-in lifter may use (`ai_models`, whose policy hides
  /// the ones that are off or still in testing). When it can't be read, the last
  /// list saved on this device, then the built-in names: never an error, so
  /// imports keep working. Re-read when AI assistant and Import open
  /// ([refreshAiModels]).
  AiModelsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'aiModelsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$aiModelsNotifierHash();

  @$internal
  @override
  AiModelsNotifier create() => AiModelsNotifier();
}

String _$aiModelsNotifierHash() => r'1ae228ea045e373edd8aa0b5f322307c3557d2d9';

/// The models the signed-in lifter may use (`ai_models`, whose policy hides
/// the ones that are off or still in testing). When it can't be read, the last
/// list saved on this device, then the built-in names: never an error, so
/// imports keep working. Re-read when AI assistant and Import open
/// ([refreshAiModels]).

abstract class _$AiModelsNotifier extends $AsyncNotifier<AiModelCatalog> {
  FutureOr<AiModelCatalog> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<AiModelCatalog>, AiModelCatalog>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<AiModelCatalog>, AiModelCatalog>,
              AsyncValue<AiModelCatalog>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The models the signed-in lifter picked, by provider; a provider that isn't
/// here follows Recommended. Kept on this device like the key it runs with,
/// but per account, so one lifter's pick is never another's.

@ProviderFor(AiModelPicksNotifier)
final aiModelPicksProvider = AiModelPicksNotifierProvider._();

/// The models the signed-in lifter picked, by provider; a provider that isn't
/// here follows Recommended. Kept on this device like the key it runs with,
/// but per account, so one lifter's pick is never another's.
final class AiModelPicksNotifierProvider
    extends
        $AsyncNotifierProvider<
          AiModelPicksNotifier,
          Map<CloudAiProvider, AiModelPick>
        > {
  /// The models the signed-in lifter picked, by provider; a provider that isn't
  /// here follows Recommended. Kept on this device like the key it runs with,
  /// but per account, so one lifter's pick is never another's.
  AiModelPicksNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'aiModelPicksProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$aiModelPicksNotifierHash();

  @$internal
  @override
  AiModelPicksNotifier create() => AiModelPicksNotifier();
}

String _$aiModelPicksNotifierHash() =>
    r'b6bcbed2b854f3ef58c420b262722d33623eecec';

/// The models the signed-in lifter picked, by provider; a provider that isn't
/// here follows Recommended. Kept on this device like the key it runs with,
/// but per account, so one lifter's pick is never another's.

abstract class _$AiModelPicksNotifier
    extends $AsyncNotifier<Map<CloudAiProvider, AiModelPick>> {
  FutureOr<Map<CloudAiProvider, AiModelPick>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              AsyncValue<Map<CloudAiProvider, AiModelPick>>,
              Map<CloudAiProvider, AiModelPick>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<Map<CloudAiProvider, AiModelPick>>,
                Map<CloudAiProvider, AiModelPick>
              >,
              AsyncValue<Map<CloudAiProvider, AiModelPick>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Which of [provider]'s models runs, and the ones to choose from.

@ProviderFor(aiModelChoice)
final aiModelChoiceProvider = AiModelChoiceFamily._();

/// Which of [provider]'s models runs, and the ones to choose from.

final class AiModelChoiceProvider
    extends
        $FunctionalProvider<
          AsyncValue<AiModelChoice>,
          AiModelChoice,
          FutureOr<AiModelChoice>
        >
    with $FutureModifier<AiModelChoice>, $FutureProvider<AiModelChoice> {
  /// Which of [provider]'s models runs, and the ones to choose from.
  AiModelChoiceProvider._({
    required AiModelChoiceFamily super.from,
    required CloudAiProvider super.argument,
  }) : super(
         retry: null,
         name: r'aiModelChoiceProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$aiModelChoiceHash();

  @override
  String toString() {
    return r'aiModelChoiceProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<AiModelChoice> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<AiModelChoice> create(Ref ref) {
    final argument = this.argument as CloudAiProvider;
    return aiModelChoice(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AiModelChoiceProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$aiModelChoiceHash() => r'149dd3576b0032553ff297163504c3f00cf69832';

/// Which of [provider]'s models runs, and the ones to choose from.

final class AiModelChoiceFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<AiModelChoice>, CloudAiProvider> {
  AiModelChoiceFamily._()
    : super(
        retry: null,
        name: r'aiModelChoiceProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// Which of [provider]'s models runs, and the ones to choose from.

  AiModelChoiceProvider call(CloudAiProvider provider) =>
      AiModelChoiceProvider._(argument: provider, from: this);

  @override
  String toString() => r'aiModelChoiceProvider';
}
