import 'dart:convert';

import 'package:genkit_apple_intelligence/genkit_apple_intelligence.dart';
import 'package:genkit_mlkit_genai/genkit_mlkit_genai.dart';

import 'plugins/chrome_ai.dart';

/// Counts a request's tokens against the on-device model's context window,
/// where the platform can (#204). Character caps keep prompts small, but
/// tokens per character vary by language: text like Japanese or Chinese can
/// be a token a character, so a capped prompt can still overflow.
abstract interface class OnDeviceTokenCounter {
  /// How many tokens [system], [prompt] and [schema] take as input, and the
  /// model's window (input and reply together). Null when this request can't
  /// be counted, in which case the caller sends it as it is.
  Future<({int used, int window})?> measure({String? system, required String prompt, Map<String, dynamic>? schema});
}

/// Apple Intelligence: `tokenCount(for:)` (iOS / macOS 26.4 and later)
/// against `contextSize`. The schema is counted as text, which is close to
/// what guided generation adds.
class AppleTokenCounter implements OnDeviceTokenCounter {
  const AppleTokenCounter(this.api, this.contextSize);

  final AppleIntelligenceApi api;
  final int contextSize;

  @override
  Future<({int used, int window})?> measure({
    String? system,
    required String prompt,
    Map<String, dynamic>? schema,
  }) async {
    try {
      final used = await api.countTokens(_joined(system, prompt, schema));
      return used == null ? null : (used: used, window: contextSize);
    } catch (_) {
      return null;
    }
  }
}

/// Gemini Nano: ML Kit's `countTokens()` against `getTokenLimit()`. ML Kit
/// reads the schema from the prompt, as `mlKitRequestFor` puts it there.
class MlKitTokenCounter implements OnDeviceTokenCounter {
  const MlKitTokenCounter(this.api, this.tokenLimit);

  final MlKitGenAiApi api;
  final int tokenLimit;

  @override
  Future<({int used, int window})?> measure({
    String? system,
    required String prompt,
    Map<String, dynamic>? schema,
  }) async {
    try {
      final used = await api.countTokens(_joined(system, prompt, schema));
      return used == null ? null : (used: used, window: tokenLimit);
    } catch (_) {
      return null;
    }
  }
}

/// Chrome's built-in AI: `measureContextUsage()` in a session with the system
/// prompt, against its `contextWindow`.
class ChromeTokenCounter implements OnDeviceTokenCounter {
  const ChromeTokenCounter(this.api);

  final ChromeAiApi api;

  @override
  Future<({int used, int window})?> measure({String? system, required String prompt, Map<String, dynamic>? schema}) =>
      api.measure(system: system, prompt: prompt, schema: schema);
}

String _joined(String? system, String prompt, Map<String, dynamic>? schema) => [
  ?system,
  prompt,
  if (schema != null) jsonEncode(schema),
].join('\n\n');

/// Tokens kept free beyond the reply cap: the platforms wrap a request in
/// their own framing, which a plain count doesn't see.
const kTokenMargin = 64;

/// The prompt for as many of a request's lines as fit the on-device context.
///
/// [build] renders the prompt from the first `keep` of [lines] lines, which
/// are in the order they should survive (most important first). The whole
/// prompt is tried first; while it's over the window less the reply cap
/// ([maxOutputTokens]) and [kTokenMargin], lines are dropped from the end in
/// proportion to the overflow, and it's counted again. With no [counter], or
/// one that can't count this request, the whole prompt is returned, as
/// before counting existed.
Future<String> fitPrompt({
  required OnDeviceTokenCounter? counter,
  String? system,
  Map<String, dynamic>? schema,
  required int maxOutputTokens,
  required int lines,
  required String Function(int keep) build,
}) async {
  var keep = lines;
  var prompt = build(keep);
  if (counter == null) return prompt;
  for (var attempt = 0; attempt < 6 && keep > 0; attempt++) {
    final m = await counter.measure(system: system, prompt: prompt, schema: schema);
    if (m == null) return prompt;
    final budget = m.window - maxOutputTokens - kTokenMargin;
    if (m.used <= budget) return prompt;
    final scaled = budget <= 0 ? 0 : (keep * budget / m.used).floor();
    keep = scaled < keep ? scaled : keep - 1;
    prompt = build(keep);
  }
  return prompt;
}
