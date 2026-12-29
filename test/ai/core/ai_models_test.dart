import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/ai/core/ai_model.dart';
import 'package:nomorex/features/ai/core/ai_models_provider.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/core/ai_task.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_fakes.dart';

const _claude = CloudAiProvider.anthropic;
const _sonnet = AiModel(provider: _claude, apiName: 'claude-s', displayName: 'Claude S', isRecommended: true);
const _haiku = AiModel(provider: _claude, apiName: 'claude-h', displayName: 'Claude H');
const _next = AiModel(provider: _claude, apiName: 'claude-a-next', displayName: 'Claude A Next', isPublic: false);
const _gpt = AiModel(provider: CloudAiProvider.openai, apiName: 'gpt', displayName: 'GPT', isRecommended: true);

const AiModelPick _pickHaiku = (apiName: 'claude-h', displayName: 'Claude H');

void main() {
  group('which model runs', () {
    AiModelChoice resolve(List<AiModel> models, {AiModelPick? pick, bool Function(String)? canCall}) =>
        resolveAiModelChoice(_claude, catalog: AiModelCatalog(models), pick: pick, canCall: canCall);

    test('Recommended, when nothing is picked', () {
      final c = resolve([_next, _haiku, _gpt, _sonnet]);
      expect(c.current, _sonnet);
      expect(c.picked, isNull);
      expect(c.models, [_sonnet, _haiku, _next], reason: 'recommended first, testing last, only this provider');
    });

    test('the picked one', () => expect(resolve([_sonnet, _haiku], pick: _pickHaiku).current, _haiku));

    test('Recommended once the picked one is gone, naming it', () {
      final c = resolve([_sonnet], pick: _pickHaiku);
      expect(c.current, _sonnet);
      expect(c.movedFrom, 'Claude H');
    });

    test('one this app cannot call is treated as gone', () {
      final c = resolve([_sonnet, _haiku], pick: _pickHaiku, canCall: (n) => n != 'claude-h');
      expect(c.models, [_sonnet]);
      expect(c.movedFrom, 'Claude H');
    });

    test('a recommended model this app cannot call falls back to another public one', () {
      expect(resolve([_sonnet, _next, _haiku], canCall: (n) => n != 'claude-s').current, _haiku);
    });

    test('with only the built-in names, a pick is kept: missing there does not mean off', () {
      final c = resolveAiModelChoice(_claude, catalog: AiModelCatalog.builtIn(), pick: _pickHaiku);
      expect(c.current.apiName, 'claude-h');
      expect(c.movedFrom, isNull);
    });

    test('every built-in model has a name', () {
      for (final p in CloudAiProvider.values) {
        final m = builtInAiModel(p);
        expect(m.apiName, kCloudModels[p]![ModelTier.standard]);
        expect(m.displayName, isNot(m.apiName));
      }
    });
  });

  group('the list', () {
    late FakeModelServer server;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      server = FakeModelServer([_sonnet, _haiku]);
    });

    ProviderContainer open() {
      final container = ProviderContainer(overrides: aiModelOverrides(server));
      addTearDown(container.dispose);
      return container;
    }

    Future<AiModelChoice> choice(ProviderContainer c, [CloudAiProvider p = _claude]) =>
        c.read(aiModelChoiceProvider(p).future);

    test('falls back to the last saved list, where a missing pick is still gone', () async {
      await choice(open());
      server.offline = true;
      final container = open();
      expect((await choice(container)).models.map((m) => m.apiName), ['claude-s', 'claude-h']);
      await container
          .read(aiModelPicksProvider.notifier)
          .pick(_claude, const AiModel(provider: _claude, apiName: 'claude-x', displayName: 'Claude X'));
      expect((await choice(container)).movedFrom, 'Claude X');
    });

    test('then to the built-in names', () async {
      server.offline = true;
      expect((await choice(open())).current.apiName, 'claude-sonnet-5-5');
    });

    test('a saved list is never shown to another account, and signing out clears it', () async {
      server.models = [_sonnet, _next];
      await choice(open());
      server
        ..offline = true
        ..userId = 'u2';
      expect((await choice(open())).models.map((m) => m.apiName), ['claude-sonnet-5-5']);

      server.userId = null;
      await choice(open());
      expect((await SharedPreferences.getInstance()).containsKey(AiModelsNotifier.savedKey), isFalse);
    });

    test('a pick belongs to the account that made it', () async {
      final first = open();
      await first.read(aiModelPicksProvider.notifier).pick(_claude, _haiku);
      expect((await choice(first)).current.apiName, 'claude-h');
      server.userId = 'u2';
      expect((await choice(open())).picked, isNull);
      server.userId = 'u1';
      expect((await choice(open())).current.apiName, 'claude-h');
    });

    test('a new recommendation reaches a lifter who picked nothing', () async {
      final container = open();
      expect((await choice(container)).current.apiName, 'claude-s');
      server.models = const [
        AiModel(provider: _claude, apiName: 'claude-h', displayName: 'Claude H', isRecommended: true),
        AiModel(provider: _claude, apiName: 'claude-s', displayName: 'Claude S'),
      ];
      container.invalidate(aiModelsProvider);
      expect((await choice(container)).current.apiName, 'claude-h');
    });

    test('a Gemini model the plugin would send elsewhere is left out', () async {
      server.models = const [
        AiModel(provider: CloudAiProvider.gemini, apiName: 'gemini-3.6-flash', displayName: 'New', isRecommended: true),
        AiModel(provider: CloudAiProvider.gemini, apiName: 'gemini-3.5-flash', displayName: 'Gemini 3.5 Flash'),
      ];
      final c = await choice(open(), CloudAiProvider.gemini);
      expect(c.models.single.apiName, 'gemini-3.5-flash');
      expect(c.current.apiName, 'gemini-3.5-flash');
    });
  });
}
