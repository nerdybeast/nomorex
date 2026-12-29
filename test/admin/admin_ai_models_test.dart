import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/constants/app_constants.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/features/admin/models/admin_audit_entry.dart';
import 'package:nomorex/features/admin/providers/admin_ai_models_provider.dart';
import 'package:nomorex/features/admin/screens/admin_ai_model_screen.dart';
import 'package:nomorex/features/admin/screens/admin_ai_models_screen.dart';
import 'package:nomorex/features/admin/screens/admin_screen.dart';
import 'package:nomorex/features/admin/utils/admin_route_guard.dart';
import 'package:nomorex/features/admin/utils/audit_entry_text.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/core/ai_provider_exception.dart';
import 'package:nomorex/features/ai/providers/ai_key_check_provider.dart';
import 'package:nomorex/features/auth/providers/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../ai/core/ai_fakes.dart';
import 'admin_test_support.dart';
import 'admin_users_fakes.dart';

Map<String, dynamic> _row(
  String provider,
  String apiName,
  String name, {
  bool enabled = true,
  bool public = true,
  bool recommended = false,
  String? note,
}) => {
  'id': 'id_$apiName',
  'provider': provider,
  'api_name': apiName,
  'display_name': name,
  'note': note,
  'enabled': enabled,
  'is_public': public,
  'is_default': recommended,
};

class _Server {
  List<Map<String, dynamic>> rows = [
    _row('anthropic', 'claude-main', 'Claude Main', recommended: true),
    _row('anthropic', 'claude-small', 'Claude Small', note: 'Costs less'),
    _row('anthropic', 'claude-new', 'Claude New', public: false),
    _row('gemini', 'gemini-3.5-flash', 'Gemini 3.5 Flash', recommended: true),
    _row('openai', 'gpt-old', 'GPT Old', enabled: false),
    _row('someone_new', 'x-1', 'X 1'),
  ];
  final calls = <(String, Map<String, dynamic>)>[];
  Object? error;
  bool failLoad = false;
}

class _FakeModels extends AdminAiModelsNotifier {
  _FakeModels(this.server);
  final _Server server;

  @override
  Future<List<Map<String, dynamic>>> fetchRows() async {
    if (server.failLoad) throw const PostgrestException(message: 'boom');
    return server.rows;
  }
}

class _FakeActions extends AdminAiModelActionsNotifier {
  _FakeActions(this.server);
  final _Server server;

  @override
  Future<void> callRpc(String fn, Map<String, dynamic> params) async {
    server.calls.add((fn, params));
    // Answer later, like the network, so an auto-disposed notifier would show.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (server.error case final error?) throw error;
  }
}

void main() {
  late _Server server;
  late List<(CloudAiProvider, String, String)> tests;
  AiErrorCode? testFailure;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    tests = [];
    testFailure = null;
  });

  Future<GoRouter> pump(
    WidgetTester tester, {
    String location = AppConstants.routeAdminAiModels,
    Set<String> roles = adminRoles,
    Set<CloudAiProvider> keys = const {CloudAiProvider.anthropic},
    Size size = const Size(1000, 1100),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: AppConstants.routeProfile,
          builder: (_, _) => const Scaffold(body: Text('Profile screen')),
          routes: [
            GoRoute(path: 'ai-assistant', builder: (_, _) => const Scaffold(body: Text('AI assistant screen'))),
          ],
        ),
        GoRoute(
          path: AppConstants.routeAdmin,
          redirect: (_, _) => adminRouteRedirect(() async => roles),
          builder: (_, _) => const AdminScreen(),
          routes: [
            GoRoute(
              path: 'ai-models',
              builder: (_, _) => const AdminAiModelsScreen(),
              routes: [
                GoRoute(path: 'new', builder: (_, _) => const AdminAiModelScreen()),
                GoRoute(
                  path: ':modelId',
                  builder: (_, state) => AdminAiModelScreen(modelId: state.pathParameters['modelId']),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          currentAuthUserProvider.overrideWithValue(kSignedInAdmin),
          rolesOverride(roles),
          ...aiDeviceOverrides(keys: FakeAiKeyStore(keys: {for (final p in keys) p: 'key-${p.id}'})),
          adminAiModelsProvider.overrideWith(() => _FakeModels(server)),
          adminAiModelActionsProvider.overrideWith(() => _FakeActions(server)),
          aiModelCheckerProvider.overrideWithValue((provider, key, apiName) async {
            tests.add((provider, key, apiName));
            if (testFailure case final code?) throw AiProviderException(code, provider: provider);
          }),
        ],
        child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String apiName) => tap(tester, find.byKey(ValueKey('admin_ai_model_$apiName')));
  Finder key(String name) => find.byKey(Key('admin_ai_model_$name'));
  Finder inside(String name, String text) => find.descendant(of: key(name), matching: find.text(text));
  Finder button(String label) => find.widgetWithText(FilledButton, label);
  Switch recommended(WidgetTester tester) =>
      tester.widget<Switch>(find.descendant(of: key('recommended'), matching: find.byType(Switch)));

  Future<void> openAdd(WidgetTester tester, {String provider = 'Claude'}) async {
    await tap(tester, find.byKey(const Key('admin_ai_models_add')));
    await tap(tester, inside('provider', provider));
  }

  group('list', () {
    testWidgets('groups models by provider and marks their state', (tester) async {
      await pump(tester);
      Finder pill(String model, String label) =>
          find.descendant(of: find.byKey(ValueKey('admin_ai_model_$model')), matching: find.text(label));
      expect(pill('claude-main', 'Recommended'), findsOneWidget);
      expect(pill('claude-new', 'Testing'), findsOneWidget);
      expect(pill('gpt-old', 'Off'), findsOneWidget);
      for (final label in ['Recommended', 'Testing', 'Off']) {
        expect(pill('claude-small', label), findsNothing);
      }
      expect(
        find.descendant(of: find.byKey(const ValueKey('admin_ai_models_openai')), matching: find.text('GPT Old')),
        findsOneWidget,
      );
      expect(find.text('X 1'), findsNothing, reason: 'a provider this app does not know is skipped');
    });

    testWidgets('a failed load says so and can be tried again', (tester) async {
      server.failLoad = true;
      await pump(tester);
      expect(find.text("Couldn't load the AI models"), findsOneWidget);
      server.failLoad = false;
      await tap(tester, find.text('Try again'));
      expect(find.text('Claude Main'), findsOneWidget);
    });

    testWidgets('a non-admin is sent to Profile, from the form too', (tester) async {
      final router = await pump(tester, roles: {'tester'});
      expect(find.text('Profile screen'), findsOneWidget);
      router.go(AppConstants.routeAdminAiModelNew);
      await tester.pumpAndSettle();
      expect(find.text('Profile screen'), findsOneWidget);
    });

    testWidgets('the hub lists it', (tester) async {
      await pump(tester, location: AppConstants.routeAdmin);
      await tap(tester, find.text('AI models'));
      expect(find.byKey(const Key('admin_ai_models_add')), findsOneWidget);
    });
  });

  group('adding', () {
    testWidgets('starts with testers and saves what was typed', (tester) async {
      await pump(tester);
      await openAdd(tester);
      expect(find.text('Only admins and testers can pick it.'), findsOneWidget);
      expect(recommended(tester).onChanged, isNull, reason: 'not until everyone can use it');
      await tester.enterText(key('api_name'), ' claude-next ');
      await tester.enterText(key('display_name'), 'Claude Next');
      await tester.enterText(key('note'), 'Reads dense files better');
      await tap(tester, key('save'));
      expect(server.calls.single.$1, 'admin_create_ai_model');
      expect(server.calls.single.$2, {
        'p_provider': 'anthropic',
        'p_api_name': 'claude-next',
        'p_display_name': 'Claude Next',
        'p_note': 'Reads dense files better',
        'p_audience': 'testers',
        'p_recommended': false,
      });
      expect(find.text('Added Claude Next.'), findsOneWidget);
      expect(find.byKey(const Key('admin_ai_models_add')), findsOneWidget, reason: 'back on the list');
    });

    testWidgets('missing, malformed and repeated names are caught before saving', (tester) async {
      await pump(tester);
      await openAdd(tester);
      await tap(tester, key('save'));
      expect(find.text('Enter the API name'), findsOneWidget);
      expect(find.text('Enter a display name'), findsOneWidget);
      await tester.enterText(key('api_name'), 'anthropic/claude');
      await tester.pumpAndSettle();
      expect(find.textContaining('Only letters, numbers'), findsOneWidget);
      await tester.enterText(key('api_name'), 'claude-main');
      await tester.pumpAndSettle();
      expect(find.text("It's already in the list"), findsOneWidget);
      expect(server.calls, isEmpty);
    });

    testWidgets('for everyone and recommended asks once, then saves both', (tester) async {
      await pump(tester);
      await openAdd(tester);
      await tester.enterText(key('api_name'), 'claude-next');
      await tester.enterText(key('display_name'), 'Claude Next');
      await tap(tester, inside('audience', 'Everyone'));
      await tap(tester, find.descendant(of: key('recommended'), matching: find.byType(Switch)));
      await tap(tester, key('save'));
      expect(find.text('Make Claude Next available to everyone?'), findsOneWidget);
      await tap(tester, button('Make available'));
      expect(server.calls.single.$2, containsPair('p_audience', 'everyone'));
      expect(server.calls.single.$2, containsPair('p_recommended', true));
    });

    testWidgets('leaving Everyone clears Recommended', (tester) async {
      await pump(tester);
      await openAdd(tester);
      await tap(tester, inside('audience', 'Everyone'));
      await tap(tester, find.descendant(of: key('recommended'), matching: find.byType(Switch)));
      expect(recommended(tester).value, isTrue);
      await tap(tester, inside('audience', 'Testers'));
      expect(recommended(tester).value, isFalse);
    });

    testWidgets('a Gemini name the app cannot call warns, and can still be added', (tester) async {
      await pump(tester, keys: {CloudAiProvider.gemini});
      await openAdd(tester, provider: 'Gemini');
      await tester.enterText(key('api_name'), 'gemini-3.6-flash');
      await tester.pumpAndSettle();
      expect(key('not_callable'), findsOneWidget);
      expect(key('test'), findsNothing);
      await tester.enterText(key('display_name'), 'Gemini 3.6 Flash');
      await tap(tester, key('save'));
      expect(server.calls.single.$2, containsPair('p_api_name', 'gemini-3.6-flash'));
    });

    testWidgets('a refused save stays on the form with the reason', (tester) async {
      await pump(tester);
      server.error = const PostgrestException(message: 'duplicate: claude-next is already in the list', code: 'P0001');
      await openAdd(tester);
      await tester.enterText(key('api_name'), 'claude-next');
      await tester.enterText(key('display_name'), 'Claude Next');
      await tap(tester, key('save'));
      expect(find.text('Claude-next is already in the list.'), findsOneWidget);
      expect(key('save'), findsOneWidget);
    });
  });

  group('Test model', () {
    testWidgets('works with the saved key, and a changed name needs a new test', (tester) async {
      await pump(tester);
      await openAdd(tester);
      await tester.enterText(key('api_name'), 'claude-next');
      await tester.pumpAndSettle();
      await tap(tester, key('test'));
      expect(tests, [(CloudAiProvider.anthropic, 'key-anthropic', 'claude-next')]);
      expect(find.text('Works with your Claude key.'), findsOneWidget);
      await tester.enterText(key('api_name'), 'claude-nex');
      await tester.pumpAndSettle();
      expect(key('test_result'), findsNothing);
    });

    testWidgets('says when the provider does not know the name', (tester) async {
      testFailure = AiErrorCode.modelNotFound;
      await pump(tester);
      await openAdd(tester);
      await tester.enterText(key('api_name'), 'claude-nxt');
      await tester.pumpAndSettle();
      await tap(tester, key('test'));
      expect(find.textContaining("Anthropic doesn't know this name"), findsOneWidget);
    });

    testWidgets('an outage is not reported as a typo', (tester) async {
      testFailure = AiErrorCode.unavailable;
      await pump(tester);
      await open(tester, 'claude-new');
      await tap(tester, key('test'));
      expect(find.textContaining("Claude isn't available right now"), findsOneWidget);
    });

    testWidgets('needs a name', (tester) async {
      await pump(tester);
      await openAdd(tester);
      await tap(tester, key('test'));
      expect(find.text('Enter the API name first.'), findsOneWidget);
      expect(tests, isEmpty);
    });

    testWidgets('without a key, points to AI assistant', (tester) async {
      await pump(tester, keys: {});
      await open(tester, 'claude-new');
      expect(key('no_key'), findsOneWidget);
      expect(key('test'), findsNothing);
      await tap(tester, find.text('Open AI assistant'));
      expect(find.text('AI assistant screen'), findsOneWidget);
    });
  });

  group('editing', () {
    testWidgets('fills in the model, with its API name fixed', (tester) async {
      await pump(tester);
      await open(tester, 'claude-small');
      expect(tester.widget<TextField>(key('api_name')).readOnly, isTrue);
      expect(find.text('Costs less'), findsOneWidget);
      expect(key('provider'), findsNothing);
      await tester.enterText(key('note'), '');
      await tap(tester, key('save'));
      expect(server.calls.single.$1, 'admin_update_ai_model');
      expect(server.calls.single.$2, {
        'p_model_id': 'id_claude-small',
        'p_display_name': 'Claude Small',
        'p_note': '',
        'p_audience': 'everyone',
        'p_recommended': false,
      });
    });

    testWidgets('limiting to testers asks, naming where lifters go', (tester) async {
      await pump(tester);
      await open(tester, 'claude-small');
      await tap(tester, inside('audience', 'Testers'));
      await tap(tester, key('save'));
      expect(find.text('Limit Claude Small to testers?'), findsOneWidget);
      expect(find.textContaining('Lifters who picked it move to Recommended (Claude Main)'), findsOneWidget);
      await tap(tester, button('Cancel'));
      expect(server.calls, isEmpty);
      await tap(tester, key('save'));
      await tap(tester, button('Limit'));
      expect(server.calls.single.$2, containsPair('p_audience', 'testers'));
    });

    testWidgets('turning off asks first', (tester) async {
      await pump(tester);
      await open(tester, 'claude-new');
      await tap(tester, inside('audience', 'Off'));
      await tap(tester, key('save'));
      expect(find.text('Turn off Claude New?'), findsOneWidget);
      expect(find.textContaining('Testers who picked it'), findsOneWidget);
      await tap(tester, button('Turn off'));
      expect(server.calls.single.$2, containsPair('p_audience', 'off'));
    });

    testWidgets('deleting asks first', (tester) async {
      await pump(tester);
      await open(tester, 'claude-new');
      await tap(tester, key('delete'));
      expect(find.text('Delete Claude New?'), findsOneWidget);
      await tap(tester, button('Delete'));
      expect(server.calls.single.$1, 'admin_delete_ai_model');
      expect(server.calls.single.$2, {'p_model_id': 'id_claude-new'});
      expect(find.text('Deleted Claude New.'), findsOneWidget);
    });

    testWidgets('the recommended model is locked on, but can be renamed', (tester) async {
      await pump(tester);
      await open(tester, 'claude-main');
      expect(key('locked'), findsOneWidget);
      expect(recommended(tester).value, isTrue);
      expect(recommended(tester).onChanged, isNull);
      expect(key('delete'), findsNothing);
      await tap(tester, inside('audience', 'Off'));
      await tester.enterText(key('display_name'), 'Claude Main 2');
      await tap(tester, key('save'));
      expect(server.calls.single.$2, containsPair('p_audience', 'everyone'));
      expect(server.calls.single.$2, containsPair('p_recommended', true));
      expect(server.calls.single.$2, containsPair('p_display_name', 'Claude Main 2'));
    });

    testWidgets('a link to a deleted model says so', (tester) async {
      await pump(tester, location: AppConstants.routeAdminAiModel('gone'));
      expect(find.text('That model no longer exists.'), findsOneWidget);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, size: const Size(360, 700));
      await open(tester, 'claude-main');
      expect(tester.takeException(), isNull);
    });
  });

  test('the audit log words each change', () {
    AdminAuditEntry entry(String action, Map<String, dynamic> details) => AdminAuditEntry.fromJson({
      'id': '1',
      'actor_email': 'a@a.com',
      'action': action,
      'details': {'name': 'Claude New', ...details},
      'created_at': '2026-12-28T00:00:00Z',
    });
    expect(
      describeAuditEntry(entry('ai_model_created', {'audience': 'testers', 'recommended': false})),
      'a@a.com added the AI model Claude New (testers only)',
    );
    expect(
      describeAuditEntry(entry('ai_model_updated', {
        'old_audience': 'testers', 'audience': 'everyone', 'old_recommended': false, 'recommended': true,
      })),
      'a@a.com changed the AI model Claude New (available to everyone, recommended)',
    );
    expect(
      describeAuditEntry(entry('ai_model_updated', {
        'old_audience': 'everyone', 'audience': 'everyone', 'old_recommended': true, 'recommended': true,
      })),
      'a@a.com changed the AI model Claude New',
    );
    expect(describeAuditEntry(entry('ai_model_deleted', {})), 'a@a.com deleted the AI model Claude New');
  });
}
