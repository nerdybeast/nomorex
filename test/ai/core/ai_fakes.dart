import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:genkit/genkit.dart';
import 'package:genkit_mlkit_genai/genkit_mlkit_genai.dart';
import 'package:nomorex/features/ai/core/ai_key_store.dart';
import 'package:nomorex/features/ai/core/ai_model.dart';
import 'package:nomorex/features/ai/core/ai_models_provider.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/core/model_router_provider.dart';
import 'package:nomorex/features/ai/utils/import_file_cache.dart';
import 'package:nomorex/features/ai/utils/import_file_cache_memory.dart';

/// Keys held in memory. [failing] makes every call fail the way a Linux
/// device with no keyring does.
class FakeAiKeyStore implements AiKeyStore {
  FakeAiKeyStore({Map<CloudAiProvider, String>? keys, this.failing = false}) : keys = {...?keys};

  final Map<CloudAiProvider, String> keys;
  final bool failing;

  void _check() {
    if (failing) throw KeyStorageUnavailableException(StateError('no keyring'));
  }

  @override
  Future<String?> read(CloudAiProvider provider) async {
    _check();
    return keys[provider];
  }

  @override
  Future<void> write(CloudAiProvider provider, String key) async {
    _check();
    keys[provider] = key;
  }

  @override
  Future<void> delete(CloudAiProvider provider) async {
    _check();
    keys.remove(provider);
  }
}

/// A phone without Gemini Nano. Tests run as Android, so without this the
/// status check reaches for the real plugin, which a plain `test()` has no
/// binding for, and logs a failure each time.
class UnavailableMlKit implements MlKitGenAiApi {
  const UnavailableMlKit();

  @override
  Future<MlKitModelStatus> status() async =>
      MlKitModelStatus(availability: MlKitModelAvailability.unavailable, sdkInt: 0, deviceModel: '');

  @override
  Future<void> startDownload() => throw UnsupportedError('no Gemini Nano here');

  @override
  Future<MlKitGenerateResponse> generate(MlKitGenerateRequest request) => throw UnsupportedError('no Gemini Nano here');

  @override
  Future<int?> countTokens(String prompt) async => null;
}

/// A Genkit with one fake model, `fake/model`, the same trick the Deno tests
/// use. [respond] answers each call; it can throw, or return a failed or
/// blocked response.
Genkit fakeGenkit(Future<ModelResponse> Function(ModelRequest request, int call) respond) {
  final ai = Genkit(promptDir: null, isDevEnv: false);
  var calls = 0;
  ai.defineModel(name: 'fake/model', fn: (req, ctx) => respond(req, ++calls));
  return ai;
}

ModelResponse textResponse(String text, {FinishReason finishReason = FinishReason.stop}) => ModelResponse(
  finishReason: finishReason,
  message: Message(role: Role.model, content: [TextPart(text: text)]),
);

/// The `ai_models` rows the signed-in lifter would get. By default, the ones
/// the app has built in.
class FakeModelServer {
  FakeModelServer([List<AiModel>? models]) : models = models ?? AiModelCatalog.builtIn().models;

  List<AiModel> models;
  String? userId = 'u1';
  bool offline = false;
  int reads = 0;
}

class _FakeAiModels extends AiModelsNotifier {
  _FakeAiModels(this.server);

  final FakeModelServer server;

  @override
  String? watchUserId() => server.userId;

  @override
  Future<List<Map<String, dynamic>>> fetchRows() async {
    server.reads++;
    if (server.offline) throw StateError('offline');
    return [for (final m in server.models) m.toJson()];
  }
}

class _FakeAiModelPicks extends AiModelPicksNotifier {
  _FakeAiModelPicks(this.server);

  final FakeModelServer server;

  @override
  String? watchUserId() => server.userId;
}

List<Override> aiModelOverrides([FakeModelServer? server]) {
  final s = server ?? FakeModelServer();
  return [
    aiModelsProvider.overrideWith(() => _FakeAiModels(s)),
    aiModelPicksProvider.overrideWith(() => _FakeAiModelPicks(s)),
  ];
}

/// What any test touching AI needs instead of the device: keys in memory
/// ([keys], none by default, so imports take the hosted path or offer the
/// settings), the models in [models], imports cached in memory and no Gemini
/// Nano. Tests also need
/// `SharedPreferences.setMockInitialValues`.
List<Override> aiDeviceOverrides({FakeAiKeyStore? keys, ImportFileCache? cache, FakeModelServer? models}) => [
  aiKeyStoreProvider.overrideWithValue(keys ?? FakeAiKeyStore()),
  importFileCacheProvider.overrideWithValue(cache ?? MemoryImportFileCache()),
  mlKitGenAiProvider.overrideWithValue(const UnavailableMlKit()),
  ...aiModelOverrides(models),
];
