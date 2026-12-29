import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../ai/core/ai_provider.dart';
import '../../ai/core/plugins/cloud_plugins.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/admin_ai_model.dart';
import 'admin_users_provider.dart';

part 'admin_ai_models_provider.g.dart';

/// Every AI model in the catalog, off ones included, the recommended one first
/// within each provider. Re-read on every visit, like the other admin lists.
@riverpod
class AdminAiModelsNotifier extends _$AdminAiModelsNotifier {
  @override
  Future<List<AdminAiModel>> build() async {
    final user = ref.watch(currentAuthUserProvider);
    if (user == null) return const [];
    return [for (final row in await fetchRows()) ?AdminAiModel.fromJson(row)];
  }

  // Network call, split out so tests can override it.
  Future<List<Map<String, dynamic>>> fetchRows() async {
    final rows = await Supabase.instance.client.rpc('admin_list_ai_models');
    return [for (final row in rows as List) Map<String, dynamic>.from(row as Map)];
  }
}

/// Adds, edits and deletes AI models. Loading while a change is saved; each
/// change rethrows on failure after leaving the error in its state.
@riverpod
class AdminAiModelActionsNotifier extends _$AdminAiModelActionsNotifier {
  @override
  FutureOr<void> build() {}

  Future<void> create({
    required CloudAiProvider provider,
    required String apiName,
    required String displayName,
    required String note,
    required AiModelAudience audience,
    required bool recommended,
  }) => _run('admin_create_ai_model', {
    'p_provider': provider.id,
    'p_api_name': apiName,
    'p_display_name': displayName,
    'p_note': note,
    'p_audience': audience.dbValue,
    'p_recommended': recommended,
  });

  /// Saves the whole form, so an empty [note] clears it.
  Future<void> edit(
    String id, {
    required String displayName,
    required String note,
    required AiModelAudience audience,
    required bool recommended,
  }) => _run('admin_update_ai_model', {
    'p_model_id': id,
    'p_display_name': displayName,
    'p_note': note,
    'p_audience': audience.dbValue,
    'p_recommended': recommended,
  });

  Future<void> delete(String id) => _run('admin_delete_ai_model', {'p_model_id': id});

  Future<void> _run(String fn, Map<String, dynamic> params) async {
    state = const AsyncLoading();
    try {
      await callRpc(fn, params);
      ref.invalidate(adminAiModelsProvider);
      ref.invalidate(adminAuditLogProvider);
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  // Network call, split out so tests can override it.
  Future<void> callRpc(String fn, Map<String, dynamic> params) => Supabase.instance.client.rpc(fn, params: params);
}

/// Whether this version of the app can call a model, by the name typed so far.
@riverpod
Future<bool> aiModelCallable(Ref ref, CloudAiProvider provider, String apiName) => canCallCloudModel(provider, apiName);
