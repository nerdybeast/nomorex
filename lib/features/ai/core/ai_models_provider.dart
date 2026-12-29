import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/providers/auth_provider.dart';
import 'ai_model.dart';
import 'ai_provider.dart';
import 'ai_task.dart';
import 'plugins/cloud_plugins.dart';

part 'ai_models_provider.g.dart';

/// Imports wait for the list, so a slow connection falls back rather than
/// holding one up.
const _fetchTimeout = Duration(seconds: 6);

/// The models the signed-in lifter may use (`ai_models`, whose policy hides
/// the ones that are off or still in testing). When it can't be read, the last
/// list saved on this device, then the built-in names: never an error, so
/// imports keep working. Re-read when AI assistant and Import open
/// ([refreshAiModels]).
@Riverpod(keepAlive: true)
class AiModelsNotifier extends _$AiModelsNotifier {
  static const savedKey = 'ai_models_saved';

  @override
  Future<AiModelCatalog> build() async {
    final ref = this.ref;
    final userId = watchUserId();
    if (userId == null) {
      // A tester's models mustn't show for whoever signs in next.
      await _write(null);
      return AiModelCatalog.builtIn();
    }
    try {
      final models = _parse(await fetchRows().timeout(_fetchTimeout));
      // Every provider always has a recommended model, so none at all means
      // the read went wrong.
      if (models.isEmpty) throw StateError('no AI models');
      if (ref.mounted) {
        await _write(jsonEncode({'user': userId, 'models': [for (final m in models) m.toJson()]}));
      }
      return AiModelCatalog(models);
    } catch (e) {
      debugPrint('[ai] loading the AI models failed: $e');
    }
    final saved = await _readSaved(userId);
    return saved == null ? AiModelCatalog.builtIn() : AiModelCatalog(saved);
  }

  List<AiModel> _parse(List<dynamic> rows) => [
    for (final row in rows) ?AiModel.fromJson(Map<String, dynamic>.from(row as Map)),
  ];

  Future<List<AiModel>?> _readSaved(String userId) async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(savedKey);
      if (text == null) return null;
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['user'] != userId) return null;
      final models = _parse(json['models'] as List);
      return models.isEmpty ? null : models;
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(String? value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      value == null ? await prefs.remove(savedKey) : await prefs.setString(savedKey, value);
    } catch (_) {
      // Only the offline fallback is lost.
    }
  }

  // Split out so tests can override them.
  String? watchUserId() => ref.watch(currentAuthUserProvider.select((u) => u?.id));

  Future<List<Map<String, dynamic>>> fetchRows() => Supabase.instance.client
      .from('ai_models')
      .select('provider, api_name, display_name, note, is_public, is_default');
}

/// Re-reads the models, unless they're being read right now (as when this is
/// the first thing to need them).
void refreshAiModels(WidgetRef ref) {
  if (!ref.read(aiModelsProvider).isLoading) ref.invalidate(aiModelsProvider);
}

/// The models the signed-in lifter picked, by provider; a provider that isn't
/// here follows Recommended. Kept on this device like the key it runs with,
/// but per account, so one lifter's pick is never another's.
@Riverpod(keepAlive: true)
class AiModelPicksNotifier extends _$AiModelPicksNotifier {
  static String prefKey(String userId, CloudAiProvider provider) => 'ai_model_pick_${userId}_${provider.id}';

  String? _userId;

  @override
  Future<Map<CloudAiProvider, AiModelPick>> build() async {
    final userId = _userId = watchUserId();
    if (userId == null) return const {};
    try {
      final prefs = await SharedPreferences.getInstance();
      return {
        for (final p in CloudAiProvider.values)
          if (prefs.getStringList(prefKey(userId, p)) case [final apiName, final displayName])
            p: (apiName: apiName, displayName: displayName),
      };
    } catch (_) {
      return const {};
    }
  }

  /// Picks [model] for [provider], or Recommended when it's null.
  Future<void> pick(CloudAiProvider provider, AiModel? model) async {
    final current = await future;
    final userId = _userId;
    state = AsyncData({
      for (final e in current.entries)
        if (e.key != provider) e.key: e.value,
      if (model != null) provider: (apiName: model.apiName, displayName: model.displayName),
    });
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = prefKey(userId, provider);
      model == null ? await prefs.remove(key) : await prefs.setStringList(key, [model.apiName, model.displayName]);
    } catch (_) {
      // Not saved; the choice still applies for this session.
    }
  }

  // Split out so tests can override it.
  String? watchUserId() => ref.watch(currentAuthUserProvider.select((u) => u?.id));
}

/// Which of [provider]'s models runs, and the ones to choose from.
@Riverpod(keepAlive: true)
Future<AiModelChoice> aiModelChoice(Ref ref, CloudAiProvider provider) async {
  final catalogFuture = ref.watch(aiModelsProvider.future);
  final picksFuture = ref.watch(aiModelPicksProvider.future);
  final catalog = await catalogFuture;
  final picks = await picksFuture;
  final uncallable = <String>{};
  for (final m in catalog.models) {
    // The built-in names are known to work, so asking the plugin (a download
    // on the web) waits until there's another one.
    if (m.provider != provider || kCloudModels[provider]!.containsValue(m.apiName)) continue;
    try {
      if (!await canCallCloudModel(provider, m.apiName)) uncallable.add(m.apiName);
    } catch (_) {
      // The plugin didn't load, so nothing says this model can't be called.
    }
  }
  return resolveAiModelChoice(
    provider,
    catalog: catalog,
    pick: picks[provider],
    canCall: (name) => !uncallable.contains(name),
  );
}
