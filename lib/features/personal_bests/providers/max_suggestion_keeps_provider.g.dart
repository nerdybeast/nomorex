// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'max_suggestion_keeps_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// When the lifter last answered "Keep" to a suggested current max, by
/// exercise id (#234). A suggestion then waits for sets logged after that,
/// so it isn't asked again until new evidence arrives.
///
/// Saved on the device: it only quiets a prompt, and losing it just asks
/// once more. If the device can't store it (or in widget tests, where there's
/// no platform plugin), nothing is remembered past this session.

@ProviderFor(MaxSuggestionKeepsNotifier)
final maxSuggestionKeepsProvider = MaxSuggestionKeepsNotifierProvider._();

/// When the lifter last answered "Keep" to a suggested current max, by
/// exercise id (#234). A suggestion then waits for sets logged after that,
/// so it isn't asked again until new evidence arrives.
///
/// Saved on the device: it only quiets a prompt, and losing it just asks
/// once more. If the device can't store it (or in widget tests, where there's
/// no platform plugin), nothing is remembered past this session.
final class MaxSuggestionKeepsNotifierProvider
    extends
        $AsyncNotifierProvider<
          MaxSuggestionKeepsNotifier,
          Map<String, DateTime>
        > {
  /// When the lifter last answered "Keep" to a suggested current max, by
  /// exercise id (#234). A suggestion then waits for sets logged after that,
  /// so it isn't asked again until new evidence arrives.
  ///
  /// Saved on the device: it only quiets a prompt, and losing it just asks
  /// once more. If the device can't store it (or in widget tests, where there's
  /// no platform plugin), nothing is remembered past this session.
  MaxSuggestionKeepsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'maxSuggestionKeepsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$maxSuggestionKeepsNotifierHash();

  @$internal
  @override
  MaxSuggestionKeepsNotifier create() => MaxSuggestionKeepsNotifier();
}

String _$maxSuggestionKeepsNotifierHash() =>
    r'3a9ffe9d4d320a8b7f2952063088716aa232095f';

/// When the lifter last answered "Keep" to a suggested current max, by
/// exercise id (#234). A suggestion then waits for sets logged after that,
/// so it isn't asked again until new evidence arrives.
///
/// Saved on the device: it only quiets a prompt, and losing it just asks
/// once more. If the device can't store it (or in widget tests, where there's
/// no platform plugin), nothing is remembered past this session.

abstract class _$MaxSuggestionKeepsNotifier
    extends $AsyncNotifier<Map<String, DateTime>> {
  FutureOr<Map<String, DateTime>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<Map<String, DateTime>>, Map<String, DateTime>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<Map<String, DateTime>>,
                Map<String, DateTime>
              >,
              AsyncValue<Map<String, DateTime>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
