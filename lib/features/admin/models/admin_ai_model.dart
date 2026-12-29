import '../../ai/core/ai_provider.dart';

/// Who can use a model: the admin's one choice, stored as the `enabled` and
/// `is_public` columns.
enum AiModelAudience {
  off('Off'),
  testers('Testers'),
  everyone('Everyone');

  const AiModelAudience(this.label);

  final String label;

  /// What `admin_create_ai_model` and `admin_update_ai_model` take.
  String get dbValue => name;
}

/// One row of `ai_models`, as `admin_list_ai_models` returns it.
class AdminAiModel {
  const AdminAiModel({
    required this.id,
    required this.provider,
    required this.apiName,
    required this.displayName,
    required this.audience,
    this.note,
    this.isRecommended = false,
  });

  final String id;
  final CloudAiProvider provider;

  /// The provider's own name for it, which never changes here.
  final String apiName;
  final String displayName;
  final String? note;
  final AiModelAudience audience;
  final bool isRecommended;

  /// Null for a provider this version of the app doesn't know.
  static AdminAiModel? fromJson(Map<String, dynamic> json) {
    final provider = CloudAiProvider.fromId(json['provider'] as String?);
    if (provider == null) return null;
    return AdminAiModel(
      id: json['id'] as String,
      provider: provider,
      apiName: json['api_name'] as String,
      displayName: json['display_name'] as String,
      note: json['note'] as String?,
      audience: json['enabled'] != true
          ? AiModelAudience.off
          : json['is_public'] == true
              ? AiModelAudience.everyone
              : AiModelAudience.testers,
      isRecommended: json['is_default'] == true,
    );
  }
}
