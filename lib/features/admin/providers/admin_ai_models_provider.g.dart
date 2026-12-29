// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'admin_ai_models_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Every AI model in the catalog, off ones included, the recommended one first
/// within each provider. Re-read on every visit, like the other admin lists.

@ProviderFor(AdminAiModelsNotifier)
final adminAiModelsProvider = AdminAiModelsNotifierProvider._();

/// Every AI model in the catalog, off ones included, the recommended one first
/// within each provider. Re-read on every visit, like the other admin lists.
final class AdminAiModelsNotifierProvider
    extends $AsyncNotifierProvider<AdminAiModelsNotifier, List<AdminAiModel>> {
  /// Every AI model in the catalog, off ones included, the recommended one first
  /// within each provider. Re-read on every visit, like the other admin lists.
  AdminAiModelsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'adminAiModelsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$adminAiModelsNotifierHash();

  @$internal
  @override
  AdminAiModelsNotifier create() => AdminAiModelsNotifier();
}

String _$adminAiModelsNotifierHash() =>
    r'036756c97094ec4d7dc5ed207668a81495128449';

/// Every AI model in the catalog, off ones included, the recommended one first
/// within each provider. Re-read on every visit, like the other admin lists.

abstract class _$AdminAiModelsNotifier
    extends $AsyncNotifier<List<AdminAiModel>> {
  FutureOr<List<AdminAiModel>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<AdminAiModel>>, List<AdminAiModel>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<AdminAiModel>>, List<AdminAiModel>>,
              AsyncValue<List<AdminAiModel>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Adds, edits and deletes AI models. Loading while a change is saved; each
/// change rethrows on failure after leaving the error in its state.

@ProviderFor(AdminAiModelActionsNotifier)
final adminAiModelActionsProvider = AdminAiModelActionsNotifierProvider._();

/// Adds, edits and deletes AI models. Loading while a change is saved; each
/// change rethrows on failure after leaving the error in its state.
final class AdminAiModelActionsNotifierProvider
    extends $AsyncNotifierProvider<AdminAiModelActionsNotifier, void> {
  /// Adds, edits and deletes AI models. Loading while a change is saved; each
  /// change rethrows on failure after leaving the error in its state.
  AdminAiModelActionsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'adminAiModelActionsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$adminAiModelActionsNotifierHash();

  @$internal
  @override
  AdminAiModelActionsNotifier create() => AdminAiModelActionsNotifier();
}

String _$adminAiModelActionsNotifierHash() =>
    r'82bfdc2f10ef9afa0977c641363653a1c0cc8ef6';

/// Adds, edits and deletes AI models. Loading while a change is saved; each
/// change rethrows on failure after leaving the error in its state.

abstract class _$AdminAiModelActionsNotifier extends $AsyncNotifier<void> {
  FutureOr<void> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<void>, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<void>, void>,
              AsyncValue<void>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether this version of the app can call a model, by the name typed so far.

@ProviderFor(aiModelCallable)
final aiModelCallableProvider = AiModelCallableFamily._();

/// Whether this version of the app can call a model, by the name typed so far.

final class AiModelCallableProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether this version of the app can call a model, by the name typed so far.
  AiModelCallableProvider._({
    required AiModelCallableFamily super.from,
    required (CloudAiProvider, String) super.argument,
  }) : super(
         retry: null,
         name: r'aiModelCallableProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$aiModelCallableHash();

  @override
  String toString() {
    return r'aiModelCallableProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    final argument = this.argument as (CloudAiProvider, String);
    return aiModelCallable(ref, argument.$1, argument.$2);
  }

  @override
  bool operator ==(Object other) {
    return other is AiModelCallableProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$aiModelCallableHash() => r'f698692adcd006524609e3bcf428275a68de6743';

/// Whether this version of the app can call a model, by the name typed so far.

final class AiModelCallableFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<bool>, (CloudAiProvider, String)> {
  AiModelCallableFamily._()
    : super(
        retry: null,
        name: r'aiModelCallableProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether this version of the app can call a model, by the name typed so far.

  AiModelCallableProvider call(CloudAiProvider provider, String apiName) =>
      AiModelCallableProvider._(argument: (provider, apiName), from: this);

  @override
  String toString() => r'aiModelCallableProvider';
}
