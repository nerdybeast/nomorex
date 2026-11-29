// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ai_import_runs_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The imports being uploaded or read on this device, by import id, newest
/// last. Several run side by side; each finishes even if the screen that
/// started it closes. A run leaves once its job row records the outcome
/// (`aiImportJobsProvider` then lists it); one that stopped before it had a
/// row stays here, failed, until it's tried again or dismissed.

@ProviderFor(AiImportRunsNotifier)
final aiImportRunsProvider = AiImportRunsNotifierProvider._();

/// The imports being uploaded or read on this device, by import id, newest
/// last. Several run side by side; each finishes even if the screen that
/// started it closes. A run leaves once its job row records the outcome
/// (`aiImportJobsProvider` then lists it); one that stopped before it had a
/// row stays here, failed, until it's tried again or dismissed.
final class AiImportRunsNotifierProvider
    extends $NotifierProvider<AiImportRunsNotifier, Map<String, ImportRun>> {
  /// The imports being uploaded or read on this device, by import id, newest
  /// last. Several run side by side; each finishes even if the screen that
  /// started it closes. A run leaves once its job row records the outcome
  /// (`aiImportJobsProvider` then lists it); one that stopped before it had a
  /// row stays here, failed, until it's tried again or dismissed.
  AiImportRunsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'aiImportRunsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$aiImportRunsNotifierHash();

  @$internal
  @override
  AiImportRunsNotifier create() => AiImportRunsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, ImportRun> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, ImportRun>>(value),
    );
  }
}

String _$aiImportRunsNotifierHash() =>
    r'ad874fbda42d707e4d0b86402e2043533c2ec8b9';

/// The imports being uploaded or read on this device, by import id, newest
/// last. Several run side by side; each finishes even if the screen that
/// started it closes. A run leaves once its job row records the outcome
/// (`aiImportJobsProvider` then lists it); one that stopped before it had a
/// row stays here, failed, until it's tried again or dismissed.

abstract class _$AiImportRunsNotifier
    extends $Notifier<Map<String, ImportRun>> {
  Map<String, ImportRun> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Map<String, ImportRun>, Map<String, ImportRun>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, ImportRun>, Map<String, ImportRun>>,
              Map<String, ImportRun>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
