// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'personal_bests_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(PersonalBestsNotifier)
final personalBestsProvider = PersonalBestsNotifierProvider._();

final class PersonalBestsNotifierProvider
    extends $AsyncNotifierProvider<PersonalBestsNotifier, List<PersonalBest>> {
  PersonalBestsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'personalBestsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$personalBestsNotifierHash();

  @$internal
  @override
  PersonalBestsNotifier create() => PersonalBestsNotifier();
}

String _$personalBestsNotifierHash() =>
    r'ac15a9844970a369e7bb2b29862a4fa912fb7e43';

abstract class _$PersonalBestsNotifier
    extends $AsyncNotifier<List<PersonalBest>> {
  FutureOr<List<PersonalBest>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<PersonalBest>>, List<PersonalBest>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<PersonalBest>>, List<PersonalBest>>,
              AsyncValue<List<PersonalBest>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
