import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nomorex/features/ai/models/ai_import_limits.dart';
import 'package:nomorex/features/ai/providers/ai_import_gate_provider.dart';
import 'package:nomorex/features/ai/screens/ai_import_screen.dart';
import 'package:nomorex/features/ai/widgets/ai_import_jobs_section.dart';

import 'ai_import_job_fakes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The launch surface (#88): the entry point, the one-time notice and every
/// message a user can meet when they can't import or an import fails.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakeGate gate;

  /// A screen that links to the import screen, as the "New" menus do (their
  /// entry is tested in test/shell/), and the import screen itself.
  Future<GoRouter> pump(WidgetTester tester, AiImportCheck check, {Object? consentError}) async {
    gate = FakeGate(check, consentError: consentError);
    final router = GoRouter(
      initialLocation: '/shell/home',
      routes: [
        GoRoute(
          path: '/shell/home',
          builder: (_, _) => Scaffold(
            appBar: AppBar(title: const Text('Workouts')),
            body: Builder(
              builder: (context) => Column(
                children: [
                  const Text('Workouts screen'),
                  TextButton(
                    key: const Key('ai_import_entry'),
                    onPressed: () => context.push('/ai-import'),
                    child: const Text('Import'),
                  ),
                ],
              ),
            ),
          ),
        ),
        GoRoute(path: '/ai-import', builder: (_, _) => const AiImportScreen()),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...jobOverrides(
            FakeJobServer(),
            FakeSubscriber(),
            limits: AiImportLimits(
              maxImages: 8,
              maxPdfPages: 10,
              maxImageBytes: 7000000,
              maxPdfBytes: 20000000,
              enabled: true,
            ),
          ),
          aiImportGateProvider.overrideWith(() => gate),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> openImport(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('ai_import_entry')));
    await tester.pumpAndSettle();
  }

  testWidgets('opens on the file pickers when an import can start', (tester) async {
    await pump(tester, const AiImportCheck(allowed: true));
    await openImport(tester);
    expect(find.byKey(const Key('ai_import_choose_images')), findsOneWidget);
  });

  group('one-time notice', () {
    const firstTime = AiImportCheck(allowed: false, reason: 'consent_required');

    testWidgets('comes before any file can be chosen, and names Anthropic', (tester) async {
      await pump(tester, firstTime);
      await openImport(tester);

      expect(find.byKey(const Key('ai_import_notice')), findsOneWidget);
      expect(find.textContaining('Anthropic'), findsWidgets);
      expect(find.textContaining('deleted from NoMoreX'), findsOneWidget);
      expect(find.byKey(const Key('ai_import_choose_images')), findsNothing);
      expect(find.byKey(const Key('ai_import_choose_pdf')), findsNothing);
    });

    testWidgets('declining leaves without recording or uploading anything', (tester) async {
      await pump(tester, firstTime);
      await openImport(tester);

      await tester.tap(find.byKey(const Key('ai_import_notice_decline')));
      await tester.pumpAndSettle();

      expect(find.text('Workouts screen'), findsOneWidget);
      expect(gate.consents.count, 0);
    });

    testWidgets('accepting records it and goes on to choosing files', (tester) async {
      await pump(tester, firstTime);
      await openImport(tester);

      await tester.tap(find.byKey(const Key('ai_import_notice_accept')));
      await tester.pumpAndSettle();

      expect(gate.consents.count, 1);
      expect(find.byKey(const Key('ai_import_notice')), findsNothing);
      expect(find.byKey(const Key('ai_import_choose_images')), findsOneWidget);
    });

    testWidgets('a failed save keeps the notice up to try again', (tester) async {
      await pump(tester, firstTime, consentError: Exception('offline'));
      await openImport(tester);

      await tester.tap(find.byKey(const Key('ai_import_notice_accept')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai_import_notice_error')), findsOneWidget);
      expect(find.byKey(const Key('ai_import_choose_images')), findsNothing);
    });
  });

  group('when an import can\'t start', () {
    Future<String> refusal(WidgetTester tester, AiImportCheck check) async {
      await pump(tester, check);
      await openImport(tester);
      expect(find.byKey(const Key('ai_import_choose_images')), findsNothing, reason: 'no files offered');
      return tester.widget<Text>(find.byKey(const Key('ai_import_refused'))).data!;
    }

    testWidgets('imports switched off', (tester) async {
      expect(
        await refusal(tester, const AiImportCheck(allowed: false, reason: 'imports_disabled')),
        'Imports are switched off right now. Try again later.',
      );
    });

    testWidgets('as many imports running as allowed, listed below', (tester) async {
      expect(
        await refusal(tester, const AiImportCheck(allowed: false, reason: 'active_import')),
        "You're running as many imports as you can at once. Wait for one to finish, then try again.",
      );
      expect(find.byKey(const Key('ai_import_history')), findsOneWidget);
    });

    testWidgets('the daily cap, and when it resets', (tester) async {
      final message = await refusal(
        tester,
        AiImportCheck(
          allowed: false,
          reason: 'daily_limit',
          dailyLimit: 5,
          resetsAt: DateTime(2026, 11, 11, 7, 30).toUtc(),
        ),
      );
      // intl separates "AM" with a narrow no-break space, so format it the same way.
      final time = DateFormat.jm().format(DateTime(2026, 11, 11, 7, 30));
      expect(message, "You've used all 5 of today's imports. You can import again at $time.");
    });

    testWidgets('the monthly cap, and when it resets', (tester) async {
      final message = await refusal(
        tester,
        AiImportCheck(
          allowed: false,
          reason: 'monthly_limit',
          monthlyLimit: 30,
          resetsAt: DateTime(2026, 12, 1).toUtc(),
        ),
      );
      expect(message, "You've used all 30 of this month's imports. You can import again on Dec 1.");
    });
  });

  group('when an import fails', () {
    Future<void> failed(WidgetTester tester, String code) async {
      final server = FakeJobServer()..jobs['u1'] = [testJob('a', 'failed', failureCode: code)];
      await tester.pumpWidget(
        ProviderScope(
          overrides: jobOverrides(server, FakeSubscriber()),
          child: const MaterialApp(home: Scaffold(body: AiImportJobsSection())),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('no workout found', (tester) async {
      await failed(tester, 'no_workout_found');
      expect(find.text("We couldn't find a workout or program in those files."), findsOneWidget);
    });

    testWidgets('too much to read in one go', (tester) async {
      await failed(tester, 'timeout');
      expect(find.text('There was too much in these files to import in one go. Split the file and import a few weeks at a time.'), findsOneWidget);
    });
  });
}
