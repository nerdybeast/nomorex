import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genkit/genkit.dart' show GenkitException, StatusCode;
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/core/utils/external_link.dart';
import 'package:nomorex/features/ai/core/ai_key_store.dart';
import 'package:nomorex/features/ai/core/ai_model.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/core/ai_provider_exception.dart';
import 'package:nomorex/features/ai/core/ai_settings_provider.dart';
import 'package:nomorex/features/ai/core/ai_task.dart';
import 'package:nomorex/features/ai/core/model_router_provider.dart';
import 'package:nomorex/features/ai/providers/ai_key_check_provider.dart';
import 'package:nomorex/features/ai/screens/ai_assistant_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/call_counter.dart';
import 'core/ai_fakes.dart';

const phone = Size(390, 1600);
const desktop = Size(1280, 1600);

class Harness {
  Harness({Map<CloudAiProvider, String>? keys, bool failingStore = false, this.checkError, this.download, this.models})
    : store = FakeAiKeyStore(keys: keys, failing: failingStore);

  /// Replaces the on-device download, so nothing reaches a platform.
  final FakeDownload? download;

  final FakeModelServer? models;
  final FakeAiKeyStore store;
  AiProviderException? checkError;
  final checked = <(CloudAiProvider, String)>[];
  final checkedModels = <String>[];
  final opened = <Uri>[];

  Future<void> pump(
    WidgetTester tester, {
    Size size = phone,
    OnDeviceStatus? onDevice,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiKeyStoreProvider.overrideWithValue(store),
          ...aiModelOverrides(models),
          onDeviceAvailabilityProvider.overrideWithValue(onDevice),
          if (download case final download?) onDeviceDownloadProvider.overrideWith(() => download),
          aiModelCheckerProvider.overrideWithValue((provider, key, model) async {
            checked.add((provider, key));
            checkedModels.add(model);
            if (checkError != null) throw checkError!;
          }),
          externalLinkOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const AiAssistantScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> choose(WidgetTester tester, CloudAiProvider provider) async {
  await tester.tap(find.byKey(Key('ai_provider_${provider.id}')));
  await tester.pumpAndSettle();
}

Future<void> enterKeyAndSave(WidgetTester tester, String key) async {
  await tester.enterText(find.byKey(const Key('ai_key_field')), key);
  await tester.tap(find.byKey(const Key('ai_save_key')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (name, size) in [('phone', phone), ('desktop', desktop)]) {
    group('on a $name', () {
      testWidgets('lists the providers with no key panel until one is chosen', (tester) async {
        await Harness().pump(tester, size: size);
        for (final p in CloudAiProvider.values) {
          expect(find.text(p.label), findsOneWidget);
        }
        expect(find.byKey(const Key('ai_key_field')), findsNothing);
        expect(find.text('Imports with your own key'), findsOneWidget);
      });

      testWidgets('a key is saved, tested, and the provider chosen', (tester) async {
        final h = Harness();
        await h.pump(tester, size: size);
        await choose(tester, CloudAiProvider.anthropic);
        expect(find.text('Claude API key'), findsOneWidget);
        expect(find.text('In use'), findsNothing, reason: 'opening a box chooses nothing');

        await enterKeyAndSave(tester, 'sk-ant-api03-abcdefghijklmnop');
        expect(find.text('Imports with Claude'), findsOneWidget);
        expect(h.checkedModels, ['claude-sonnet-5-5']);
        expect(h.checked.single, (CloudAiProvider.anthropic, 'sk-ant-api03-abcdefghijklmnop'));
        expect(h.store.keys[CloudAiProvider.anthropic], 'sk-ant-api03-abcdefghijklmnop');
        expect(find.text('Key works with Claude Sonnet 5.5.'), findsOneWidget);
        expect(find.text('In use'), findsOneWidget);
        expect(find.text('sk-ant••••••••••••mnop'), findsOneWidget, reason: 'masked, never shown whole');
        expect(find.byKey(const Key('ai_test_key')), findsOneWidget);
        expect((await SharedPreferences.getInstance()).getString('ai_cloud_provider'), 'anthropic');
      });
    });
  }

  testWidgets('a refused key is not saved', (tester) async {
    final h = Harness(checkError: AiProviderException(AiErrorCode.invalidKey, provider: CloudAiProvider.openai));
    await h.pump(tester);
    await choose(tester, CloudAiProvider.openai);
    await enterKeyAndSave(tester, 'sk-wrong');
    expect(h.store.keys, isEmpty);
    expect(find.textContaining("ChatGPT didn't accept this key"), findsOneWidget);
    expect(find.byKey(const Key('ai_key_field')), findsOneWidget);
  });

  group('a Gemini key answered with a 401', () {
    final notActive = AiProviderException(
      AiErrorCode.invalidKey,
      provider: CloudAiProvider.gemini,
      cause: GenkitException('API key not valid.', status: StatusCode.unauthenticated),
    );

    Future<Harness> pasteNewKey(WidgetTester tester, {Map<CloudAiProvider, String>? keys}) async {
      final h = Harness(checkError: notActive, keys: keys);
      await h.pump(tester);
      await choose(tester, CloudAiProvider.gemini);
      await tester.enterText(find.byKey(const Key('ai_key_field')), 'AQ.newkey');
      await tester.tap(find.byKey(const Key('ai_save_key')));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('New keys can take a minute'), findsOneWidget);
      expect(h.store.keys[CloudAiProvider.gemini], isNull);
      return h;
    }

    testWidgets('is tried again, and saved once it works', (tester) async {
      final h = await pasteNewKey(tester);
      h.checkError = null;
      await tester.pump(kNewKeyRetryDelays.first);
      await tester.pumpAndSettle();
      expect(h.checked, hasLength(2));
      expect(h.store.keys[CloudAiProvider.gemini], 'AQ.newkey');
      expect(find.text('Key works with Gemini 3.5 Flash.'), findsOneWidget);
    });

    testWidgets('is refused after about a minute', (tester) async {
      final h = await pasteNewKey(tester);
      for (final delay in kNewKeyRetryDelays) {
        await tester.pump(delay);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(h.checked, hasLength(kNewKeyRetryDelays.length + 1));
      expect(h.store.keys, isEmpty);
      expect(find.textContaining("Gemini didn't accept this key"), findsOneWidget);
    });

    testWidgets('is still saved if the lifter leaves, without undoing another choice', (tester) async {
      SharedPreferences.setMockInitialValues({'ai_cloud_provider': 'anthropic'});
      final h = await pasteNewKey(tester, keys: {CloudAiProvider.anthropic: 'sk-ant-claudekey0001'});
      final container = ProviderScope.containerOf(tester.element(find.byType(AiAssistantScreen)));
      Navigator.of(tester.element(find.byType(AiAssistantScreen))).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const SizedBox()),
      );
      await tester.pumpAndSettle();
      h.checkError = null;
      await tester.pump(kNewKeyRetryDelays.first);
      await tester.pumpAndSettle();
      expect(h.store.keys[CloudAiProvider.gemini], 'AQ.newkey');
      expect(container.read(aiSettingsProvider).value!.provider, CloudAiProvider.anthropic);
    });
  });

  testWidgets('a key that fails only for now is saved, with the reason', (tester) async {
    final h = Harness(checkError: AiProviderException(AiErrorCode.network, provider: CloudAiProvider.gemini));
    await h.pump(tester);
    await choose(tester, CloudAiProvider.gemini);
    await enterKeyAndSave(tester, 'AIzaSyAbcdefghijklmnop');
    expect(h.store.keys[CloudAiProvider.gemini], 'AIzaSyAbcdefghijklmnop');
    expect(find.textContaining('Saved, but the test failed.'), findsOneWidget);
    expect(find.textContaining("Couldn't reach Gemini"), findsOneWidget);
  });

  testWidgets('an empty key asks for one and calls nothing', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await choose(tester, CloudAiProvider.gemini);
    await tester.tap(find.byKey(const Key('ai_save_key')));
    await tester.pumpAndSettle();
    expect(h.checked, isEmpty);
    expect(find.text('Paste your Gemini API key first.'), findsOneWidget);
  });

  testWidgets('testing a saved key, and switching keeps each key', (tester) async {
    SharedPreferences.setMockInitialValues({'ai_cloud_provider': 'gemini'});
    final h = Harness(keys: {CloudAiProvider.gemini: 'AIzaSyGeminiKey0001', CloudAiProvider.anthropic: 'sk-ant-claudekey0001'});
    await h.pump(tester);
    expect(find.text('In use'), findsOneWidget);
    expect(find.text('Key saved'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ai_test_key')));
    await tester.pumpAndSettle();
    expect(h.checked.single, (CloudAiProvider.gemini, 'AIzaSyGeminiKey0001'));
    expect(find.text('Key works with Gemini 3.5 Flash.'), findsOneWidget);

    await choose(tester, CloudAiProvider.anthropic);
    expect(find.text('sk-ant••••••••••••0001'), findsOneWidget);
    expect(find.textContaining('Key works'), findsNothing, reason: 'each provider has its own check');
    expect(h.store.keys.length, 2);
  });

  testWidgets('removing a key asks first, then deletes it', (tester) async {
    SharedPreferences.setMockInitialValues({'ai_cloud_provider': 'openai'});
    final h = Harness(keys: {CloudAiProvider.openai: 'sk-proj-openaikey0001'});
    await h.pump(tester);
    await tester.ensureVisible(find.byKey(const Key('ai_remove_key')));
    await tester.tap(find.byKey(const Key('ai_remove_key')));
    await tester.pumpAndSettle();
    expect(find.text('Remove ChatGPT key?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Remove key').last);
    await tester.pumpAndSettle();
    expect(h.store.keys, isEmpty);
    expect(find.byKey(const Key('ai_key_field')), findsOneWidget);
    expect(find.text('Key saved'), findsNothing);
  });

  testWidgets('the get-a-key link opens the provider page', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await choose(tester, CloudAiProvider.anthropic);
    await tester.tap(find.byKey(const Key('ai_get_key')));
    await tester.pumpAndSettle();
    expect(h.opened.single.host, 'platform.claude.com');
  });

  testWidgets('the free-tier note shows for Gemini only', (tester) async {
    await Harness().pump(tester);
    await choose(tester, CloudAiProvider.gemini);
    expect(find.byKey(const Key('ai_gemini_note')), findsOneWidget);
    await choose(tester, CloudAiProvider.anthropic);
    expect(find.byKey(const Key('ai_gemini_note')), findsNothing);
  });

  testWidgets('a device that cannot store keys says so instead of offering a field', (tester) async {
    await Harness(failingStore: true).pump(tester);
    expect(find.byKey(const Key('ai_key_storage_unavailable')), findsOneWidget);
    expect(find.byKey(const Key('ai_provider_gemini')), findsNothing);
  });

  group('choosing a provider and model', () {
    const claude = CloudAiProvider.anthropic;
    const sonnet = AiModel(
      provider: claude,
      apiName: 'claude-sonnet-5-5',
      displayName: 'Claude Sonnet 5.5',
      isRecommended: true,
    );
    const haiku = AiModel(
      provider: claude,
      apiName: 'claude-haiku-5-5',
      displayName: 'Claude Haiku 5.5',
      note: 'Costs less',
    );
    const next = AiModel(provider: claude, apiName: 'claude-next', displayName: 'Claude Next', isPublic: false);
    const gemini = AiModel(
      provider: CloudAiProvider.gemini,
      apiName: 'gemini-3.5-flash',
      displayName: 'Gemini 3.5 Flash',
      isRecommended: true,
    );
    const bothKeys = {claude: 'sk-ant-claudekey0001', CloudAiProvider.gemini: 'AIzaSyGeminiKey0001'};
    final picker = find.byKey(const Key('ai_model_picker'));
    Finder option(String name) => find.byKey(Key('ai_model_option_$name'));

    Future<Harness> pumpClaude(
      WidgetTester tester, {
      List<AiModel> models = const [sonnet, haiku, gemini],
      Map<String, Object> prefs = const {},
      Size size = phone,
      AiProviderException? checkError,
    }) async {
      SharedPreferences.setMockInitialValues({'ai_cloud_provider': 'anthropic', ...prefs});
      final h = Harness(keys: bothKeys, models: FakeModelServer(models), checkError: checkError);
      await h.pump(tester, size: size);
      return h;
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('opening another box leaves imports alone; its button switches them', (tester) async {
      await pumpClaude(tester);
      expect(find.byKey(const Key('ai_use_provider')), findsNothing, reason: 'Claude is already in use');
      await choose(tester, CloudAiProvider.gemini);
      expect(find.text('Gemini API key'), findsOneWidget);
      expect(find.text('Claude API key'), findsNothing, reason: 'one box at a time');
      expect(find.text('Imports with Claude'), findsOneWidget);

      await tap(tester, find.text('Use Gemini for imports'));
      expect(find.text('Imports with Gemini'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString('ai_cloud_provider'), 'gemini');
      await choose(tester, CloudAiProvider.gemini);
      expect(find.text('Gemini API key'), findsNothing, reason: 'the arrow closes it too');
    });

    testWidgets('a provider with no key says imports stay where they are', (tester) async {
      await pumpClaude(tester);
      await choose(tester, CloudAiProvider.openai);
      expect(find.text('Imports keep using Claude until you switch.'), findsOneWidget);
      expect(find.byKey(const Key('ai_use_provider')), findsNothing);
      expect(picker, findsNothing, reason: 'the key comes first');
    });

    for (final (name, size) in [('sheet on a phone', phone), ('menu on a desktop', desktop)]) {
      testWidgets('a model is picked from a $name, tested, and kept', (tester) async {
        final h = await pumpClaude(tester, size: size);
        await tap(tester, find.byKey(const Key('ai_test_key')));
        expect(find.text('Key works with Claude Sonnet 5.5.'), findsOneWidget);

        await tap(tester, picker);
        expect(find.text('Claude Sonnet 5.5 for now. Changes when we recommend a newer one.'), findsOneWidget);
        expect(find.text('Costs less. Stays on this model.'), findsOneWidget);
        expect(find.text('Testing'), findsNothing);
        await tap(tester, option('claude-haiku-5-5'));
        expect(find.descendant(of: picker, matching: find.text('Claude Haiku 5.5')), findsOneWidget);
        expect(find.textContaining('Key works'), findsNothing, reason: 'that was the other model');

        await tap(tester, find.byKey(const Key('ai_test_key')));
        expect(h.checkedModels, ['claude-sonnet-5-5', 'claude-haiku-5-5']);
        expect(
          (await SharedPreferences.getInstance()).getStringList('ai_model_pick_u1_anthropic'),
          ['claude-haiku-5-5', 'Claude Haiku 5.5'],
        );

        await tap(tester, picker);
        await tap(tester, option('recommended'));
        expect(find.descendant(of: picker, matching: find.text('Recommended')), findsOneWidget);
      });
    }

    testWidgets('a tester sees models in testing, marked', (tester) async {
      await pumpClaude(tester, models: const [sonnet, next, gemini]);
      await tap(tester, picker);
      expect(find.text('Only admins and testers see this.'), findsOneWidget);
      expect(find.text('Testing'), findsOneWidget);
    });

    testWidgets('one model is only a name', (tester) async {
      await pumpClaude(tester, models: const [sonnet, gemini]);
      expect(find.byKey(const Key('ai_model_only')), findsOneWidget);
      expect(picker, findsNothing);
    });

    testWidgets('a picked model that is gone is said once', (tester) async {
      await pumpClaude(
        tester,
        prefs: {
          'ai_model_pick_u1_anthropic': ['claude-old', 'Claude Old'],
        },
      );
      expect(
        find.textContaining(
          'Claude Old is no longer available. Your imports now use Claude Sonnet 5.5.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await tap(tester, find.byKey(const Key('ai_model_moved_ok')));
      expect(find.byKey(const Key('ai_model_moved')), findsNothing);
      expect((await SharedPreferences.getInstance()).containsKey('ai_model_pick_u1_anthropic'), isFalse);
    });

    testWidgets('a key that cannot use the model says it is the model', (tester) async {
      await pumpClaude(tester, checkError: AiProviderException(AiErrorCode.modelNotFound, provider: claude));
      await tap(tester, find.byKey(const Key('ai_test_key')));
      expect(
        find.text("Your key works, but it can't use Claude Sonnet 5.5. "
            'Pick another model, or check your Anthropic account.'),
        findsOneWidget,
      );
    });

    // The test font is about twice as wide as Inter, so this covers large text too.
    testWidgets('fits a small phone', (tester) async {
      await pumpClaude(tester, models: const [sonnet, next, gemini], size: const Size(360, 1800));
      await tap(tester, picker);
      expect(tester.takeException(), isNull);
    });
  });

  group('on-device status', () {
    // Tests run as Android, whose model is Gemini Nano.
    testWidgets('ready', (tester) async {
      await Harness().pump(
        tester,
        onDevice: const OnDeviceStatus(OnDeviceAvailability.ready, modelName: 'mlkit/nano'),
      );
      expect(find.text('Gemini Nano'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
    });

    testWidgets('suggestions can be turned off on this device, and stay off', (tester) async {
      await Harness().pump(
        tester,
        onDevice: const OnDeviceStatus(OnDeviceAvailability.ready, modelName: 'mlkit/nano'),
      );
      final toggle = find.byKey(const Key('ai_suggestions_switch'));
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect((await SharedPreferences.getInstance()).getBool('ai_on_device_suggestions'), isFalse);
    });

    testWidgets('no Suggestions switch without an on-device model', (tester) async {
      await Harness().pump(tester, onDevice: OnDeviceStatus.unsupported);
      expect(find.byKey(const Key('ai_suggestions_switch')), findsNothing);
    });

    testWidgets('downloading shows progress', (tester) async {
      await Harness().pump(
        tester,
        onDevice: const OnDeviceStatus(OnDeviceAvailability.downloading, downloadProgress: 0.62),
      );
      expect(find.textContaining('downloading its on-device model'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.62);
    });

    testWidgets('downloadable offers the download, which the lifter starts', (tester) async {
      final download = FakeDownload();
      await Harness(download: download).pump(tester, onDevice: const OnDeviceStatus(OnDeviceAvailability.downloadable));
      expect(find.textContaining('large one-time download'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai_on_device_download')));
      await tester.pump();
      expect(download.starts.count, 1);
    });

    testWidgets("a language the model doesn't support says so, with no switch", (tester) async {
      await Harness().pump(tester, onDevice: const OnDeviceStatus(OnDeviceAvailability.unsupportedLanguage));
      expect(find.text("Gemini Nano doesn't speak your language yet"), findsOneWidget);
      expect(find.text('Ready'), findsNothing);
      expect(find.byKey(const Key('ai_suggestions_switch')), findsNothing);
    });

    testWidgets('turned off', (tester) async {
      await Harness().pump(tester, onDevice: const OnDeviceStatus(OnDeviceAvailability.disabled));
      expect(find.text('Gemini Nano is off'), findsOneWidget);
    });

    testWidgets('not available', (tester) async {
      await Harness().pump(tester, onDevice: OnDeviceStatus.unsupported);
      expect(find.text('No on-device model here'), findsOneWidget);
      expect(find.text('Suggestions on this device'), findsOneWidget);
    });

    testWidgets('hidden while this build cannot ask the device', (tester) async {
      await Harness().pump(tester);
      expect(find.byKey(const Key('ai_on_device_status')), findsNothing);
      expect(find.text('No on-device model here'), findsNothing);
      expect(find.text('Suggestions on this device'), findsNothing);
      expect(find.byKey(const Key('ai_provider_gemini')), findsOneWidget);
    });

    testWidgets('names each platform model', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await Harness().pump(tester, onDevice: const OnDeviceStatus(OnDeviceAvailability.disabled));
      expect(find.text('Apple Intelligence is off'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}

class FakeDownload extends OnDeviceDownloadNotifier {
  final starts = CallCounter();

  @override
  OnDeviceDownload build() => const OnDeviceDownload();

  @override
  Future<void> start() async => starts();
}
