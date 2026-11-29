// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ai_import_history_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Every import the user has run, for the import screen's list: every
/// status but `replaced` (a run that was run again), and `discarded` only
/// when asked for. Read [kImportHistoryPage] at a time.
///
/// Re-reads whenever [aiImportJobsProvider] does, which is what every status
/// change (start, accept, discard, Realtime, app resume) already prompts, so
/// nothing needs to invalidate this one as well.

@ProviderFor(AiImportHistoryNotifier)
final aiImportHistoryProvider = AiImportHistoryNotifierProvider._();

/// Every import the user has run, for the import screen's list: every
/// status but `replaced` (a run that was run again), and `discarded` only
/// when asked for. Read [kImportHistoryPage] at a time.
///
/// Re-reads whenever [aiImportJobsProvider] does, which is what every status
/// change (start, accept, discard, Realtime, app resume) already prompts, so
/// nothing needs to invalidate this one as well.
final class AiImportHistoryNotifierProvider
    extends $AsyncNotifierProvider<AiImportHistoryNotifier, ImportHistory> {
  /// Every import the user has run, for the import screen's list: every
  /// status but `replaced` (a run that was run again), and `discarded` only
  /// when asked for. Read [kImportHistoryPage] at a time.
  ///
  /// Re-reads whenever [aiImportJobsProvider] does, which is what every status
  /// change (start, accept, discard, Realtime, app resume) already prompts, so
  /// nothing needs to invalidate this one as well.
  AiImportHistoryNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'aiImportHistoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$aiImportHistoryNotifierHash();

  @$internal
  @override
  AiImportHistoryNotifier create() => AiImportHistoryNotifier();
}

String _$aiImportHistoryNotifierHash() =>
    r'f423ab81b18e6e5eb411a0532c1aae179c4bb89b';

/// Every import the user has run, for the import screen's list: every
/// status but `replaced` (a run that was run again), and `discarded` only
/// when asked for. Read [kImportHistoryPage] at a time.
///
/// Re-reads whenever [aiImportJobsProvider] does, which is what every status
/// change (start, accept, discard, Realtime, app resume) already prompts, so
/// nothing needs to invalidate this one as well.

abstract class _$AiImportHistoryNotifier extends $AsyncNotifier<ImportHistory> {
  FutureOr<ImportHistory> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<ImportHistory>, ImportHistory>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ImportHistory>, ImportHistory>,
              AsyncValue<ImportHistory>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The import screen's rows: [aiImportHistoryProvider] with the runs on
/// this device laid over it. Loading or failed only while the history is
/// and nothing runs here.

@ProviderFor(importList)
final importListProvider = ImportListProvider._();

/// The import screen's rows: [aiImportHistoryProvider] with the runs on
/// this device laid over it. Loading or failed only while the history is
/// and nothing runs here.

final class ImportListProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<ImportListItem>>,
          AsyncValue<List<ImportListItem>>,
          AsyncValue<List<ImportListItem>>
        >
    with $Provider<AsyncValue<List<ImportListItem>>> {
  /// The import screen's rows: [aiImportHistoryProvider] with the runs on
  /// this device laid over it. Loading or failed only while the history is
  /// and nothing runs here.
  ImportListProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'importListProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$importListHash();

  @$internal
  @override
  $ProviderElement<AsyncValue<List<ImportListItem>>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AsyncValue<List<ImportListItem>> create(Ref ref) {
    return importList(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AsyncValue<List<ImportListItem>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AsyncValue<List<ImportListItem>>>(
        value,
      ),
    );
  }
}

String _$importListHash() => r'3ebbc1938972cf7edd1f7049502c3377b7f3aef2';

/// What the sidebar lists: imports running or waiting for review, from the
/// open jobs Home reads and the runs on this device.

@ProviderFor(activeImports)
final activeImportsProvider = ActiveImportsProvider._();

/// What the sidebar lists: imports running or waiting for review, from the
/// open jobs Home reads and the runs on this device.

final class ActiveImportsProvider
    extends
        $FunctionalProvider<
          List<ImportListItem>,
          List<ImportListItem>,
          List<ImportListItem>
        >
    with $Provider<List<ImportListItem>> {
  /// What the sidebar lists: imports running or waiting for review, from the
  /// open jobs Home reads and the runs on this device.
  ActiveImportsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'activeImportsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$activeImportsHash();

  @$internal
  @override
  $ProviderElement<List<ImportListItem>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<ImportListItem> create(Ref ref) {
    return activeImports(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<ImportListItem> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<ImportListItem>>(value),
    );
  }
}

String _$activeImportsHash() => r'9b18d790149e66c7a7aebcb15c1d23e49a4af849';
