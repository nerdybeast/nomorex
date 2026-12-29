import 'package:flutter/foundation.dart';
import 'package:genkit/genkit.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/ai_generate.dart';
import '../core/ai_key_store.dart';
import '../core/ai_model.dart';
import '../core/ai_models_provider.dart';
import '../core/ai_provider.dart';
import '../core/ai_provider_exception.dart';
import '../core/ai_settings_provider.dart';
import '../core/ai_task.dart';
import '../core/plugins/cloud_plugins.dart';
import '../utils/ai_provider_info.dart';

part 'ai_key_check_provider.g.dart';

Future<void> _tinyRequest(String key, AiRoute route) async {
  final ai = Genkit(plugins: [await loadCloudPlugin(route.cloud!, key)], promptDir: null, isDevEnv: false);
  try {
    await generateWithRoute(
      ai,
      route,
      prompt: 'Reply with the single word OK.',
      timeout: const Duration(seconds: 30),
    );
  } finally {
    await ai.shutdown();
  }
}

/// Checks that [key] can use the model [apiName], with one tiny request.
/// Listing models would cost nothing, but Anthropic's plugin hides a refused
/// key there; a real request also catches an empty balance. Throws [AiProviderException].
typedef AiModelChecker = Future<void> Function(CloudAiProvider provider, String key, String apiName);

/// Overridden in tests so nothing reaches a provider.
@Riverpod(keepAlive: true)
AiModelChecker aiModelChecker(Ref ref) =>
    (provider, key, apiName) => _tinyRequest(key, cloudModelRoute(provider, apiName));

/// The waits between tries while a new Gemini key starts working. Google says
/// that takes up to a minute, and answers 401 until then.
const kNewKeyRetryDelays = [
  Duration(seconds: 5),
  Duration(seconds: 10),
  Duration(seconds: 15),
  Duration(seconds: 15),
  Duration(seconds: 20),
];

/// Whether [e] could mean a Gemini key too new to work yet. A mistyped key in
/// the older format is a 400 instead, so it's refused without waiting.
bool _mayNotBeActiveYet(AiProviderException e) {
  final cause = e.cause;
  return e.provider == CloudAiProvider.gemini &&
      e.code == AiErrorCode.invalidKey &&
      cause is GenkitException &&
      cause.status == StatusCode.unauthenticated;
}

/// The outcome of the last check on this screen.
@immutable
sealed class KeyCheck {
  const KeyCheck();
}

class KeyCheckRunning extends KeyCheck {
  const KeyCheckRunning({this.waitingForNewKey = false});

  /// Refused so far, but it may be a new key that hasn't started working.
  final bool waitingForNewKey;
}

class KeyCheckPassed extends KeyCheck {
  const KeyCheckPassed(this.modelName);

  /// The model it was checked with.
  final String modelName;
}

class KeyCheckFailed extends KeyCheck {
  const KeyCheckFailed(this.message);

  final String message;
}

/// Saves, tests and removes keys for the settings screen, and remembers the
/// last check per provider until the screen closes.
@riverpod
class AiKeyCheckNotifier extends _$AiKeyCheckNotifier {
  @override
  Map<CloudAiProvider, KeyCheck> build() => const {};

  void _set(CloudAiProvider provider, KeyCheck? check) {
    if (!ref.mounted) return;
    state = {...state}..remove(provider);
    if (check != null) state = {...state, provider: check};
  }

  /// Forgets the last check, once another model is chosen.
  void clear(CloudAiProvider provider) => _set(provider, null);

  /// Tests [key] with the chosen model first, and saves it unless the provider
  /// refused it: a key that fails only for a moment (offline, an outage, no
  /// credit yet) or only for this model is still worth keeping. A new Gemini key is tried again for about a minute
  /// ([kNewKeyRetryDelays]) before it counts as refused.
  Future<void> saveAndTest(CloudAiProvider provider, String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      _set(provider, KeyCheckFailed('Paste your ${provider.label} API key first.'));
      return;
    }
    _set(provider, const KeyCheckRunning());
    // Finishes, and saves the key, even if the lifter leaves the screen.
    final link = ref.keepAlive();
    try {
      await _saveAndTest(provider, trimmed);
    } finally {
      link.close();
    }
  }

  Future<void> _saveAndTest(CloudAiProvider provider, String trimmed) async {
    final choice = await ref.read(aiModelChoiceProvider(provider).future);
    KeyCheck result = KeyCheckPassed(choice.current.displayName);
    try {
      await _checkNewKey(provider, trimmed, choice.current.apiName);
    } on AiProviderException catch (e) {
      if (e.code == AiErrorCode.invalidKey) {
        _set(provider, KeyCheckFailed(_refused(provider)));
        return;
      }
      result = KeyCheckFailed(
        e.code == AiErrorCode.modelNotFound
            ? _modelRefused(provider, choice)
            : 'Saved, but the test failed. ${e.message}',
      );
    }
    try {
      await ref.read(aiSettingsProvider.notifier).saveKey(provider, trimmed);
    } on KeyStorageUnavailableException {
      result = const KeyCheckFailed("This device couldn't save the key.");
    }
    _set(provider, result);
  }

  Future<void> _checkNewKey(CloudAiProvider provider, String key, String model) async {
    final check = ref.read(aiModelCheckerProvider);
    for (final delay in kNewKeyRetryDelays) {
      try {
        return await check(provider, key, model);
      } on AiProviderException catch (e) {
        if (!_mayNotBeActiveYet(e)) rethrow;
      }
      _set(provider, const KeyCheckRunning(waitingForNewKey: true));
      await Future<void>.delayed(delay);
    }
    await check(provider, key, model);
  }

  /// Tests the saved key with the chosen model.
  Future<void> test(CloudAiProvider provider) async {
    _set(provider, const KeyCheckRunning());
    final choice = await ref.read(aiModelChoiceProvider(provider).future);
    try {
      final key = await ref.read(aiKeyStoreProvider).read(provider);
      if (key == null) throw AiProviderException(AiErrorCode.invalidKey, provider: provider);
      await ref.read(aiModelCheckerProvider)(provider, key, choice.current.apiName);
      _set(provider, KeyCheckPassed(choice.current.displayName));
    } on AiProviderException catch (e) {
      _set(
        provider,
        KeyCheckFailed(switch (e.code) {
          AiErrorCode.invalidKey => _refused(provider),
          AiErrorCode.modelNotFound => _modelRefused(provider, choice),
          _ => e.message,
        }),
      );
    } on KeyStorageUnavailableException {
      _set(provider, const KeyCheckFailed("This device couldn't read the saved key."));
    }
  }

  // The general message points to these settings, which is where this is.
  static String _refused(CloudAiProvider provider) =>
      "${provider.label} didn't accept this key. Check that you copied all of it, or make a new one.";

  static String _modelRefused(CloudAiProvider provider, AiModelChoice choice) =>
      "Your key works, but it can't use ${choice.current.displayName}. "
      '${choice.models.length > 1 ? 'Pick another model, or check' : 'Check'} your ${provider.company} account.';

  Future<void> remove(CloudAiProvider provider) async {
    await ref.read(aiSettingsProvider.notifier).removeKey(provider);
    _set(provider, null);
  }
}

/// The saved key for [provider], masked for display, or null when none.
@riverpod
Future<String?> maskedAiKey(Ref ref, CloudAiProvider provider) async {
  final settings = await ref.watch(aiSettingsProvider.future);
  if (!settings.savedKeys.contains(provider)) return null;
  try {
    final key = await ref.read(aiKeyStoreProvider).read(provider);
    return key == null ? null : maskKey(key);
  } on KeyStorageUnavailableException {
    return null;
  }
}
