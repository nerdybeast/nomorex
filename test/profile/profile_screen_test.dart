import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/distance_converter.dart';
import 'package:nomorex/core/constants/app_constants.dart';
import 'package:nomorex/core/utils/external_link.dart';
import 'package:nomorex/features/admin/models/app_roles.dart';
import 'package:nomorex/features/admin/providers/current_roles_provider.dart';
import 'package:nomorex/features/ai/models/smoke_test_result.dart';
import 'package:nomorex/features/ai/providers/ai_smoke_test_provider.dart';
import 'package:nomorex/features/ai/utils/genkit_call.dart';
import 'package:nomorex/features/auth/providers/auth_provider.dart';
import 'package:nomorex/features/profile/models/profile.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/profile/screens/profile_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/call_counter.dart';

const _testUser = User(
  id: 'u1',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  email: 'lifter@example.com',
  createdAt: '2026-01-15T00:00:00Z',
);

const _longUuid = 'efc6e9c2-6585-42a1-a5c2-fcac5c6c1234';

const _longIdUser = User(
  id: _longUuid,
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  email: 'lifter@example.com',
  createdAt: '2026-01-15T00:00:00Z',
);

class _RecordingAuthNotifier extends AuthNotifier {
  _RecordingAuthNotifier(this.onSignOut);
  final VoidCallback onSignOut;

  @override
  Future<void> signOut() async => onSignOut();
}

class _TestProfileNotifier extends ProfileNotifier {
  _TestProfileNotifier(
    this._profile, {
    this.onSetUnitPreference,
    this.onSetDisplayName,
    this.onSetOneRepMaxFormula,
    this.onSetDistanceUnit,
  });
  Profile? _profile;
  final void Function(DistanceUnit)? onSetDistanceUnit;
  final void Function(String)? onSetUnitPreference;
  final void Function(String)? onSetDisplayName;
  final void Function(OneRepMaxFormula)? onSetOneRepMaxFormula;

  @override
  Future<Profile?> build() async => _profile;

  @override
  Future<void> setUnitPreference(String unit) async {
    onSetUnitPreference?.call(unit);
    _profile = _profile!.copyWith(unitPreference: unit);
    ref.invalidateSelf();
    await future;
  }

  @override
  Future<void> setOneRepMaxFormula(OneRepMaxFormula formula) async {
    onSetOneRepMaxFormula?.call(formula);
    _profile = _profile!.copyWith(oneRepMaxFormula: formula);
    ref.invalidateSelf();
    await future;
  }

  @override
  Future<void> setDistanceUnit(DistanceUnit unit) async {
    onSetDistanceUnit?.call(unit);
    _profile = _profile!.copyWith(distanceUnit: unit);
    ref.invalidateSelf();
    await future;
  }

  @override
  Future<void> setDisplayName(String name) async {
    onSetDisplayName?.call(name);
    ref.invalidateSelf();
    await future;
  }
}

/// Stands in for the network call behind "Test AI connection".
class _FakeAiSmokeTestNotifier extends AiSmokeTestNotifier {
  _FakeAiSmokeTestNotifier(this._callFlow);
  final Future<SmokeTestResult> Function() _callFlow;
  final calls = CallCounter();

  @override
  Future<SmokeTestResult> callFlow() {
    calls();
    return _callFlow();
  }
}

Future<void> _pump(
  WidgetTester tester,
  Profile profile, {
  void Function(String)? onSetUnitPreference,
  void Function(String)? onSetDisplayName,
  void Function(OneRepMaxFormula)? onSetOneRepMaxFormula,
  void Function(DistanceUnit)? onSetDistanceUnit,
  User user = _testUser,
  VoidCallback? onSignOut,
  _FakeAiSmokeTestNotifier? aiSmokeTest,
  Future<bool> Function(Uri)? openLink,
  Set<String> roles = const {},
}) =>
    tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserRolesProvider.overrideWith((ref) async => roles),
        if (openLink != null) externalLinkOpenerProvider.overrideWithValue(openLink),
        if (aiSmokeTest != null) aiSmokeTestProvider.overrideWith(() => aiSmokeTest),
        currentAuthUserProvider.overrideWithValue(user),
        profileProvider.overrideWith(
          () => _TestProfileNotifier(
            profile,
            onSetUnitPreference: onSetUnitPreference,
            onSetDisplayName: onSetDisplayName,
            onSetOneRepMaxFormula: onSetOneRepMaxFormula,
            onSetDistanceUnit: onSetDistanceUnit,
          ),
        ),
        if (onSignOut != null) authProvider.overrideWith(() => _RecordingAuthNotifier(onSignOut)),
      ],
      child: const MaterialApp(home: ProfileScreen()),
    ));

void main() {
  group('admin entry point', () {
    const profile = Profile(id: 'u1', unitPreference: 'both', oneRepMaxFormula: OneRepMaxFormula.brzycki);

    testWidgets('is hidden from users who are not admins', (tester) async {
      await _pump(tester, profile);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_admin_button')), findsNothing);
      expect(find.text('ADMIN'), findsNothing);
    });

    testWidgets('is shown to admins', (tester) async {
      await _pump(tester, profile, roles: const {AppRoles.admin});
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile_admin_button')));
      expect(find.byKey(const Key('profile_admin_button')), findsOneWidget);
    });
  });

  testWidgets('offers the AI assistant settings to everyone', (tester) async {
    await _pump(tester, const Profile(id: 'u1', unitPreference: 'both', oneRepMaxFormula: OneRepMaxFormula.brzycki));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile_ai_assistant_button')), findsOneWidget);
  });

  testWidgets('shows the user id, email, and member-since date', (tester) async {
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki));
    await tester.pumpAndSettle();

    expect(find.text('u1'), findsOneWidget);
    expect(find.text('lifter@example.com'), findsOneWidget);
    expect(find.text('Jan 15, 2026'), findsOneWidget);
  });

  testWidgets('preselects the segmented button to the current preference', (tester) async {
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'lbs',
        oneRepMaxFormula: OneRepMaxFormula.brzycki));
    await tester.pumpAndSettle();

    final button = tester.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>));
    expect(button.selected, {'lbs'});
  });

  testWidgets('selecting a unit calls setUnitPreference', (tester) async {
    String? captured;

    await _pump(
      tester,
      const Profile(
      id: 'u1',
      unitPreference: 'both',
      oneRepMaxFormula: OneRepMaxFormula.brzycki),
      onSetUnitPreference: (u) => captured = u,
    );
    await tester.pumpAndSettle();

    // The display-name section sits above PREFERENCES, so the unit toggle can
    // be below the fold in the default test viewport.
    await tester.ensureVisible(find.text('kg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('kg'));
    await tester.pumpAndSettle();

    expect(captured, 'kg');
  });

  testWidgets('seeds the display-name field from the profile', (tester) async {
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki, displayName: 'BeastModeB'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byKey(const Key('profile_display_name')));
    expect(field.controller?.text, 'BeastModeB');
  });

  testWidgets('leaves the display-name field empty when none is set', (tester) async {
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byKey(const Key('profile_display_name')));
    expect(field.controller?.text, isEmpty);
  });

  testWidgets('saving the display name calls setDisplayName', (tester) async {
    String? captured;

    await _pump(
      tester,
      const Profile(
      id: 'u1',
      unitPreference: 'both',
      oneRepMaxFormula: OneRepMaxFormula.brzycki),
      onSetDisplayName: (n) => captured = n,
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('profile_display_name')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('profile_display_name')), 'BeastModeB');

    await tester.ensureVisible(find.byKey(const Key('profile_display_name_save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile_display_name_save')));
    await tester.pumpAndSettle();

    expect(captured, 'BeastModeB');
  });

  testWidgets('shows the full user id without truncation', (tester) async {
    await _pump(tester, const Profile(
        id: _longUuid,
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki), user: _longIdUser);
    await tester.pumpAndSettle();

    expect(find.text(_longUuid), findsOneWidget);
    expect(find.byType(SelectableText), findsWidgets);
    // Scoped to the id's own widget rather than every Text on screen: the
    // display-name input's hint renders with ellipsis overflow by default,
    // which has nothing to do with truncating the id.
    final idField = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .firstWhere((s) => s.data == _longUuid);
    expect(idField.maxLines, isNull);
  });

  testWidgets('copy button copies the user id to the clipboard', (tester) async {
    final copiedTexts = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedTexts.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await _pump(tester, const Profile(
        id: _longUuid,
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki), user: _longIdUser);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.copy_rounded));
    await tester.pump();

    expect(copiedTexts, [_longUuid]);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('tapping the sign-out icon shows a confirmation dialog', (tester) async {
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.logout));
    await tester.pumpAndSettle();

    expect(find.text('Log out'), findsNWidgets(2)); // dialog title + confirm button
    expect(find.text('Are you sure you want to log out?'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('cancelling the confirmation dialog does not sign out', (tester) async {
    var signedOut = false;
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki), onSignOut: () => signedOut = true);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.logout));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(signedOut, isFalse);
    expect(find.text('Are you sure you want to log out?'), findsNothing);
  });

  testWidgets('confirming Log Out signs the user out', (tester) async {
    var signedOut = false;
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'both',
        oneRepMaxFormula: OneRepMaxFormula.brzycki), onSignOut: () => signedOut = true);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.logout));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(signedOut, isTrue);
  });

  testWidgets('reflects the saved 1RM formula', (tester) async {
    await _pump(tester, const Profile(
        id: 'u1',
        unitPreference: 'kg',
        oneRepMaxFormula: OneRepMaxFormula.lander,
      ));
    await tester.pumpAndSettle();

    final button = tester.widget<SegmentedButton<OneRepMaxFormula>>(
      find.byKey(const Key('profile_1rm_formula')),
    );
    expect(button.selected, {OneRepMaxFormula.lander});
  });

  testWidgets('selecting a formula calls setOneRepMaxFormula', (tester) async {
    OneRepMaxFormula? captured;

    await _pump(
      tester,
      const Profile(
        id: 'u1',
        unitPreference: 'kg',
        oneRepMaxFormula: OneRepMaxFormula.brzycki,
      ),
      onSetOneRepMaxFormula: (f) => captured = f,
    );
    await tester.pumpAndSettle();

    // Sits at the bottom of PREFERENCES, well below the fold in the default
    // test viewport.
    await tester.ensureVisible(find.text('Epley'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Epley'));
    await tester.pumpAndSettle();

    expect(captured, OneRepMaxFormula.epley);
  });

  testWidgets('distance unit: shows the saved one and saves a change', (tester) async {
    DistanceUnit? captured;
    await _pump(
      tester,
      const Profile(id: 'u1', unitPreference: 'lbs', oneRepMaxFormula: OneRepMaxFormula.brzycki),
      onSetDistanceUnit: (u) => captured = u,
    );
    await tester.pumpAndSettle();

    final finder = find.byKey(const Key('profile_distance_unit'));
    expect(tester.widget<SegmentedButton<DistanceUnit>>(finder).selected, {DistanceUnit.metric});

    // Separate from the weight unit: lbs doesn't make distances imperial.
    await tester.ensureVisible(find.text('yd, mi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('yd, mi'));
    await tester.pumpAndSettle();

    expect(captured, DistanceUnit.imperial);
    expect(tester.widget<SegmentedButton<DistanceUnit>>(finder).selected, {DistanceUnit.imperial});
  });

  group('Test AI connection (debug builds)', () {
    const profile = Profile(id: 'u1', unitPreference: 'kg', oneRepMaxFormula: OneRepMaxFormula.brzycki);
    final button = find.byKey(const Key('profile_ai_smoke_test_button'));

    testWidgets('is shown in debug builds, idle until tapped', (tester) async {
      final fake = _FakeAiSmokeTestNotifier(
        () async => const SmokeTestResult(uid: 'u1', exerciseCount: 1, message: 'unused'),
      );
      await _pump(tester, profile, aiSmokeTest: fake);
      await tester.pumpAndSettle();

      await tester.ensureVisible(button);
      expect(find.text('Test AI connection'), findsOneWidget);
      expect(find.byKey(const Key('profile_ai_smoke_test_result')), findsNothing);
      expect(fake.calls.count, 0);
    });

    testWidgets('tapping runs the flow and shows the reply and exercise count', (tester) async {
      final fake = _FakeAiSmokeTestNotifier(
        () async => const SmokeTestResult(uid: 'u1', exerciseCount: 42, message: 'You are connected!'),
      );
      await _pump(tester, profile, aiSmokeTest: fake);
      await tester.pumpAndSettle();

      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(fake.calls.count, 1);
      final result = tester.widget<Text>(find.byKey(const Key('profile_ai_smoke_test_result')));
      expect(result.data, contains('You are connected!'));
      expect(result.data, contains('42 exercises visible to you.'));
    });

    testWidgets('a failure shows the function\'s user-facing message', (tester) async {
      final fake = _FakeAiSmokeTestNotifier(
        () async => throw const GenkitFlowException(
          'UNAVAILABLE',
          'The AI service is unavailable right now. Try again in a moment.',
          httpStatus: 503,
        ),
      );
      await _pump(tester, profile, aiSmokeTest: fake);
      await tester.pumpAndSettle();

      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        find.text('The AI service is unavailable right now. Try again in a moment.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('profile_ai_smoke_test_result')), findsNothing);
    });
  });

  group('privacy policy link', () {
    const profile = Profile(id: 'u1', unitPreference: 'kg', oneRepMaxFormula: OneRepMaxFormula.brzycki);

    testWidgets('opens the published policy', (tester) async {
      final opened = <Uri>[];
      await _pump(tester, profile, openLink: (uri) async {
        opened.add(uri);
        return true;
      });
      await tester.pumpAndSettle();

      final link = find.byKey(const Key('profile_privacy_policy'));
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();

      expect(opened, [Uri.parse(AppConstants.privacyPolicyUrl)]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('gives the address when nothing can open it', (tester) async {
      await _pump(tester, profile, openLink: (_) async => false);
      await tester.pumpAndSettle();

      final link = find.byKey(const Key('profile_privacy_policy'));
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();

      expect(find.textContaining(AppConstants.privacyPolicyUrl), findsOneWidget);
    });

    testWidgets('is a button with a name, for screen readers and role locators', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, profile, openLink: (_) async => true);
      await tester.pumpAndSettle();

      final node = tester.getSemantics(find.byKey(const Key('profile_privacy_policy')));
      expect(node.label, contains('Privacy policy'));
      expect(node.flagsCollection.isButton, isTrue);
      handle.dispose();
    });
  });
}
