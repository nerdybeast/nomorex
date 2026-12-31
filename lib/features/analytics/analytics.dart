import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../core/environment/app_environment.dart';
import 'firebase_environment.dart';

/// Product analytics: what people use, through Google Analytics for Firebase.
/// Errors and crashes stay in Sentry.
///
/// Everything goes through this interface rather than `FirebaseAnalytics`
/// directly, so widget tests (which never initialize Firebase) and platforms
/// Firebase Analytics doesn't support get [NoopAnalytics]. Calls never throw:
/// a failed analytics call must not fail the action it describes.
abstract interface class AppAnalytics {
  /// Logs [name] (one of [AnalyticsEvents]) with optional [params]. Values
  /// must be `String` or `num`. Never pass names, emails, notes or other
  /// free text a user typed.
  void logEvent(String name, [Map<String, Object>? params]);

  void logLogin();

  /// [screenName] is a route pattern such as `/workouts/:id`, never a filled
  /// in location, so record IDs don't reach analytics.
  void logScreenView(String screenName);

  Future<void> setCollectionEnabled(bool enabled);
}

/// Event names, kept in one place so reports and code agree. GA4 limits
/// names to 40 characters and reserves the `firebase_`, `google_` and `ga_`
/// prefixes.
abstract final class AnalyticsEvents {
  /// Params: `method` = `start` | `repeat` | `community`.
  static const workoutStarted = 'workout_started';

  /// Params: `from_program` = 1 | 0.
  static const workoutFinished = 'workout_finished';

  /// A workout done earlier, saved as finished without being started. Params:
  /// `from_program` = 1 | 0, `exercises`, `sets` (counts), `planned` = 1 | 0
  /// ("I already did this" on a planned workout).
  static const finishedWorkoutLogged = 'finished_workout_logged';

  /// Params: `reps`.
  static const prLogged = 'pr_logged';

  /// A current max saved from the Maxes view, or confirmed as still right.
  /// Params: `reps`.
  static const currentMaxSet = 'current_max_set';

  /// Params: `method` = `own` | `community`.
  static const programStarted = 'program_started';

  /// Saving (or saving and starting) someone else's public workout or
  /// program. Params: `content_type` = `workout` | `program`, `started` = 1 | 0.
  static const communityCopy = 'community_copy';

  /// Params: `requested_type` = `auto` | `workout` | `program` | `prs`, `rerun` = 1 | 0,
  /// `provider` = `hosted` | `anthropic` | `openai` | `gemini` (who read it).
  static const aiImportStarted = 'ai_import_started';

  /// Params: `content_type` = `workout` | `program` | `prs`, `provider` as for
  /// [aiImportStarted].
  static const aiImportAccepted = 'ai_import_accepted';
}

/// Firebase Analytics runs on Android, iOS, macOS and web. Linux and Windows
/// desktop (including CI's E2E run) get no Firebase at all.
bool get analyticsPlatformSupported =>
    kIsWeb ||
    switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };

/// Whether this build sends analytics: release builds of `beta` and
/// `production`, and debug builds only when built with
/// `--dart-define=TELEMETRY_DEBUG=true`, which is how to check events in
/// Firebase's DebugView. See [collectsTelemetry].
bool get analyticsCollectsInThisBuild => telemetryEnabledInThisBuild;

/// How long startup waits for Firebase before going on without analytics.
const firebaseInitTimeout = Duration(seconds: 5);

/// Initializes Firebase where Analytics is supported, without ever holding up
/// startup. A failure is reported to Sentry and the app runs without
/// analytics.
///
/// Each environment reports to its own Firebase project ([firebaseOptionsFor]);
/// one with none (local, and production until its project exists) starts no
/// Firebase at all.
///
/// On web, Firebase is skipped entirely in builds that don't collect, so
/// `flutter run`, cloud sessions and Playwright never contact Google. Native
/// debug builds still initialize it: the native SDKs start on their own and
/// have to be told to stop collecting.
Future<void> initFirebase() async {
  if (!analyticsPlatformSupported) return;
  final options = firebaseOptionsFor(AppEnvironment.current);
  if (options == null) return;
  if (kIsWeb && !analyticsCollectsInThisBuild) return;
  await runFirebaseInit(() async {
    await Firebase.initializeApp(options: options);
    // The native SDKs remember this across launches, so a debug build turns
    // collection off before it can log anything automatically. The user's
    // choice is applied once it loads (AnalyticsConsentNotifier).
    if (!analyticsCollectsInThisBuild) {
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);
    }
  });
}

/// Runs [initialize], giving up after [timeout]. On web, Firebase loads its
/// SDK from www.gstatic.com and never completes if that's blocked (an ad
/// blocker, a filtered network), which left the app on its splash screen.
/// A timeout isn't reported, since blockers would make it constant noise.
@visibleForTesting
Future<void> runFirebaseInit(
  Future<void> Function() initialize, {
  Duration timeout = firebaseInitTimeout,
  Future<void> Function(Object error, StackTrace stackTrace)? report,
}) async {
  try {
    await initialize().timeout(timeout);
  } on TimeoutException {
    debugPrint('[analytics] Firebase did not start within $timeout; running without analytics');
  } catch (error, stackTrace) {
    await (report ?? _reportToSentry)(error, stackTrace);
  }
}

Future<void> _reportToSentry(Object error, StackTrace stackTrace) =>
    Sentry.captureException(error, stackTrace: stackTrace);

/// [AppAnalytics] when Firebase isn't initialized.
class NoopAnalytics implements AppAnalytics {
  const NoopAnalytics();

  @override
  void logEvent(String name, [Map<String, Object>? params]) {}

  @override
  void logLogin() {}

  @override
  void logScreenView(String screenName) {}

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

class FirebaseAppAnalytics implements AppAnalytics {
  FirebaseAppAnalytics(this._analytics);

  final FirebaseAnalytics _analytics;

  @override
  void logEvent(String name, [Map<String, Object>? params]) =>
      _quietly(_analytics.logEvent(name: name, parameters: params));

  @override
  void logLogin() => _quietly(_analytics.logLogin(loginMethod: 'email'));

  @override
  void logScreenView(String screenName) =>
      _quietly(_analytics.logScreenView(screenName: screenName, screenClass: screenName));

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    try {
      await _analytics.setAnalyticsCollectionEnabled(enabled);
    } catch (e) {
      debugPrint('[analytics] setAnalyticsCollectionEnabled failed: $e');
    }
  }

  static void _quietly(Future<void> call) {
    unawaited(call.catchError((Object e) => debugPrint('[analytics] $e')));
  }
}
