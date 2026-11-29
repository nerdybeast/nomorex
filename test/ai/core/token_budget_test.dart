import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genkit/genkit.dart';
import 'package:genkit_apple_intelligence/genkit_apple_intelligence.dart';
import 'package:nomorex/features/ai/core/ai_task.dart';
import 'package:nomorex/features/ai/core/model_router_provider.dart';
import 'package:nomorex/features/ai/core/token_budget.dart';
import 'package:nomorex/features/ai/utils/suggest_exercises.dart';
import 'package:nomorex/features/ai/utils/suggest_text.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';

import 'ai_fakes.dart';

/// One token a character, the worst case the counter exists for (#204).
class _PerChar implements OnDeviceTokenCounter {
  _PerChar(this.window, {this.counts = true});

  final int window;
  final bool counts;
  final measured = <String>[];

  @override
  Future<({int used, int window})?> measure({
    String? system,
    required String prompt,
    Map<String, dynamic>? schema,
  }) async {
    measured.add(prompt);
    if (!counts) return null;
    return (used: (system?.length ?? 0) + prompt.length, window: window);
  }
}

class _Apple implements AppleIntelligenceApi {
  _Apple(this.status_);
  final AppleModelStatus status_;
  final counted = <String>[];

  @override
  Future<AppleModelStatus> status() async => status_;

  @override
  Future<AppleGenerateResponse> generate(AppleGenerateRequest request) => throw UnimplementedError();

  @override
  Future<int?> countTokens(String text) async {
    counted.add(text);
    return 1234;
  }
}

const _route = AiRoute(provider: AiRoute.onDeviceId, modelName: 'fake/model');

void main() {
  group('fitting a prompt', () {
    String build(int keep) => List.generate(keep, (i) => 'line $i ' * 10).join('\n');

    test('a prompt that fits is sent whole, counted once', () async {
      final counter = _PerChar(100000);
      final prompt = await fitPrompt(counter: counter, maxOutputTokens: 100, lines: 50, build: build);
      expect(prompt, build(50));
      expect(counter.measured, hasLength(1));
    });

    test('an overflowing prompt loses lines from the end until it fits', () async {
      final counter = _PerChar(1500);
      final prompt = await fitPrompt(counter: counter, system: 'Be brief.', maxOutputTokens: 200, lines: 50, build: build);
      expect(prompt.length + 'Be brief.'.length, lessThanOrEqualTo(1500 - 200 - kTokenMargin));
      expect(prompt, startsWith('line 0 '));
      expect(prompt.split('\n').length, greaterThan(10), reason: 'trimmed to fit, not emptied');
    });

    test("with no counter, or one that can't count, the whole prompt goes", () async {
      expect(await fitPrompt(counter: null, maxOutputTokens: 100, lines: 50, build: build), build(50));
      expect(await fitPrompt(counter: _PerChar(10, counts: false), maxOutputTokens: 100, lines: 50, build: build), build(50));
    });
  });

  test('exercise prompts drop the catalog tail, then the workout tail, keeping something of each', () {
    final order = exerciseLinePriority(3, 30);
    expect(order.first, (outline: true, index: 0));
    expect(order.sublist(1, 1 + kCatalogFloor), [for (var i = 0; i < kCatalogFloor; i++) (outline: false, index: i)]);
    expect(order.sublist(1 + kCatalogFloor, 3 + kCatalogFloor), [(outline: true, index: 1), (outline: true, index: 2)]);
    expect(order.last, (outline: false, index: 29));
    expect(order, hasLength(33));
  });

  test('a title suggestion in a dense script is trimmed to the window before the model sees it', () async {
    final requests = <ModelRequest>[];
    final ai = fakeGenkit((req, _) async {
      requests.add(req);
      return textResponse('{"title":"スクワットの日"}');
    });
    final outline = [for (var i = 0; i < 200; i++) 'フロントスクワット$i: 5 × 3 · 75%'].join('\n');

    final title = await suggestText(
      ai,
      _route,
      field: SuggestField.title,
      subject: SuggestSubject.workout,
      outline: outline,
      counter: _PerChar(4096),
    );

    expect(title, 'スクワットの日');
    final prompt = requests.single.messages.expand((m) => m.content).map((p) => p.text ?? '').join('\n');
    expect(prompt, contains('フロントスクワット0:'));
    expect(prompt, isNot(contains('フロントスクワット199:')));
    expect(prompt.length, lessThan(4096));
  });

  test('exercise suggestions are trimmed the same way', () async {
    final requests = <ModelRequest>[];
    final ai = fakeGenkit((req, _) async {
      requests.add(req);
      return textResponse('{"suggestions":[]}');
    });
    final catalog = [for (var i = 0; i < 300; i++) Exercise(id: 'e$i', name: 'エクササイズ番号$i', isPredefined: true)];
    await suggestExercises(
      ai,
      _route,
      source: ExerciseSuggestSource(noun: 'workout', outline: [for (var i = 0; i < 40; i++) 'スクワット$i: 5 × 3'].join('\n')),
      catalog: catalog,
      counter: _PerChar(2048),
    );
    final prompt = requests.single.messages.expand((m) => m.content).map((p) => p.text ?? '').join('\n');
    expect(prompt, contains('スクワット0:'));
    expect(prompt, contains('エクササイズ番号0'));
    expect(prompt.length, lessThan(2048));
  });

  group('the counter for this device', () {
    test('Apple counts with tokenCount against contextSize, the whole request together', () async {
      final apple = _Apple(
        AppleModelStatus(
          availability: AppleModelAvailability.available,
          contextSize: 4096,
          supportsImages: false,
          osVersion: '26.4.0',
        ),
      );
      final container = ProviderContainer(
        overrides: [
          appleIntelligenceProvider.overrideWithValue(apple),
          appleModelStatusProvider.overrideWith((ref) => ref.watch(appleIntelligenceProvider).status()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(appleModelStatusProvider.future);

      final m = await container.read(onDeviceTokenCounterProvider)!.measure(
        system: 'Rules',
        prompt: 'Outline',
        schema: {'type': 'object'},
      );
      expect(m, (used: 1234, window: 4096));
      expect(apple.counted.single, allOf(contains('Rules'), contains('Outline'), contains('"type":"object"')));
    });

    test('none while Apple Intelligence is preparing', () async {
      final container = ProviderContainer(
        overrides: [
          appleModelStatusProvider.overrideWith(
            (ref) async => AppleModelStatus(
              availability: AppleModelAvailability.modelNotReady,
              supportsImages: false,
              osVersion: '26.4.0',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(appleModelStatusProvider.future);
      expect(container.read(onDeviceTokenCounterProvider), isNull);
    });
  });
}
