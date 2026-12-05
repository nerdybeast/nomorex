// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'profile_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(ProfileNotifier)
final profileProvider = ProfileNotifierProvider._();

final class ProfileNotifierProvider
    extends $AsyncNotifierProvider<ProfileNotifier, Profile?> {
  ProfileNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'profileProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$profileNotifierHash();

  @$internal
  @override
  ProfileNotifier create() => ProfileNotifier();
}

String _$profileNotifierHash() => r'7b50c811ec942b215685b4ea1b9fc10629457128';

abstract class _$ProfileNotifier extends $AsyncNotifier<Profile?> {
  FutureOr<Profile?> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<Profile?>, Profile?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<Profile?>, Profile?>,
              AsyncValue<Profile?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Derived provider — returns the user's unit preference ('kg', 'lbs', or
/// 'both'), defaulting to 'both'.

@ProviderFor(unitPreference)
final unitPreferenceProvider = UnitPreferenceProvider._();

/// Derived provider — returns the user's unit preference ('kg', 'lbs', or
/// 'both'), defaulting to 'both'.

final class UnitPreferenceProvider
    extends $FunctionalProvider<String, String, String>
    with $Provider<String> {
  /// Derived provider — returns the user's unit preference ('kg', 'lbs', or
  /// 'both'), defaulting to 'both'.
  UnitPreferenceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'unitPreferenceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$unitPreferenceHash();

  @$internal
  @override
  $ProviderElement<String> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String create(Ref ref) {
    return unitPreference(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$unitPreferenceHash() => r'd98fdd7e693d88e2bcd4f979f31466c340c5b69c';

/// Derived provider — the user's distance unit, defaulting to metric. An
/// exercise's own unit wins over it ([distanceUnitFor]).

@ProviderFor(distanceUnit)
final distanceUnitProvider = DistanceUnitProvider._();

/// Derived provider — the user's distance unit, defaulting to metric. An
/// exercise's own unit wins over it ([distanceUnitFor]).

final class DistanceUnitProvider
    extends $FunctionalProvider<DistanceUnit, DistanceUnit, DistanceUnit>
    with $Provider<DistanceUnit> {
  /// Derived provider — the user's distance unit, defaulting to metric. An
  /// exercise's own unit wins over it ([distanceUnitFor]).
  DistanceUnitProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'distanceUnitProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$distanceUnitHash();

  @$internal
  @override
  $ProviderElement<DistanceUnit> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DistanceUnit create(Ref ref) {
    return distanceUnit(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DistanceUnit value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DistanceUnit>(value),
    );
  }
}

String _$distanceUnitHash() => r'b45e3760fb910f13a07c050f2363da13f4560d4c';

/// Derived provider — the formula used to estimate a 1RM from a multi-rep PR,
/// defaulting to Brzycki.

@ProviderFor(oneRepMaxFormula)
final oneRepMaxFormulaProvider = OneRepMaxFormulaProvider._();

/// Derived provider — the formula used to estimate a 1RM from a multi-rep PR,
/// defaulting to Brzycki.

final class OneRepMaxFormulaProvider
    extends
        $FunctionalProvider<
          OneRepMaxFormula,
          OneRepMaxFormula,
          OneRepMaxFormula
        >
    with $Provider<OneRepMaxFormula> {
  /// Derived provider — the formula used to estimate a 1RM from a multi-rep PR,
  /// defaulting to Brzycki.
  OneRepMaxFormulaProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'oneRepMaxFormulaProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$oneRepMaxFormulaHash();

  @$internal
  @override
  $ProviderElement<OneRepMaxFormula> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  OneRepMaxFormula create(Ref ref) {
    return oneRepMaxFormula(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OneRepMaxFormula value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OneRepMaxFormula>(value),
    );
  }
}

String _$oneRepMaxFormulaHash() => r'6cec038ccbc6afc73dcfaa9a72e799716498c6e3';

/// The signed-in user's own display name, or null if they haven't set one.

@ProviderFor(displayName)
final displayNameProvider = DisplayNameProvider._();

/// The signed-in user's own display name, or null if they haven't set one.

final class DisplayNameProvider
    extends $FunctionalProvider<String?, String?, String?>
    with $Provider<String?> {
  /// The signed-in user's own display name, or null if they haven't set one.
  DisplayNameProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'displayNameProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$displayNameHash();

  @$internal
  @override
  $ProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String? create(Ref ref) {
    return displayName(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$displayNameHash() => r'208c3dfa1df22dcc7f971db42ad147bf69d2e5a0';
