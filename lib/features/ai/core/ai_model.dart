import 'package:flutter/foundation.dart';

import 'ai_provider.dart';
import 'ai_task.dart';

/// A model a lifter can run with their own key: a row of `ai_models` they may
/// use now.
@immutable
class AiModel {
  const AiModel({
    required this.provider,
    required this.apiName,
    required this.displayName,
    this.note,
    this.isPublic = true,
    this.isRecommended = false,
  });

  final CloudAiProvider provider;

  /// The provider's own name for it, without Genkit's prefix.
  final String apiName;
  final String displayName;
  final String? note;

  /// False while only admins and testers can use it.
  final bool isPublic;
  final bool isRecommended;

  /// Null for a provider this version of the app doesn't know.
  static AiModel? fromJson(Map<String, dynamic> json) {
    final provider = CloudAiProvider.fromId(json['provider'] as String?);
    if (provider == null) return null;
    return AiModel(
      provider: provider,
      apiName: json['api_name'] as String,
      displayName: json['display_name'] as String,
      note: json['note'] as String?,
      isPublic: json['is_public'] == true,
      isRecommended: json['is_default'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'provider': provider.id,
    'api_name': apiName,
    'display_name': displayName,
    'note': note,
    'is_public': isPublic,
    'is_default': isRecommended,
  };
}

/// What `kCloudModels` names are called, for when the list has never loaded.
const _builtInNames = {
  'gemini-3.5-flash': 'Gemini 3.5 Flash',
  'claude-sonnet-5-5': 'Claude Sonnet 5.5',
  'gpt-5.5': 'GPT-5.5',
};

/// The model built into the app for [provider]'s imports.
AiModel builtInAiModel(CloudAiProvider provider) {
  final apiName = kCloudModels[provider]![ModelTier.standard]!;
  return AiModel(
    provider: provider,
    apiName: apiName,
    displayName: _builtInNames[apiName] ?? apiName,
    isRecommended: true,
  );
}

/// The models this lifter may use. [known] is false when no list has ever
/// loaded here and these are only the built-in names, so a model missing from
/// them may well still exist.
@immutable
class AiModelCatalog {
  const AiModelCatalog(this.models, {this.known = true});

  AiModelCatalog.builtIn() : this([for (final p in CloudAiProvider.values) builtInAiModel(p)], known: false);

  final List<AiModel> models;
  final bool known;
}

/// A model the lifter picked, with its name kept so it can still be named
/// once it's gone from the list.
typedef AiModelPick = ({String apiName, String displayName});

/// Which of a provider's models runs, and what there is to choose from.
@immutable
class AiModelChoice {
  const AiModelChoice({required this.models, required this.recommended, this.picked, this.movedFrom});

  /// What the lifter can pick: recommended first, models in testing last.
  final List<AiModel> models;
  final AiModel recommended;

  /// The model the lifter picked, or null when they follow Recommended.
  final AiModel? picked;

  /// The name of a picked model that's gone, until the lifter has seen that
  /// their imports moved to [recommended].
  final String? movedFrom;

  /// The model that runs.
  AiModel get current => picked ?? recommended;
}

/// Works out [provider]'s choice. [canCall] says whether this version of the
/// app can call a model; one it can't is left out, as if it weren't there.
AiModelChoice resolveAiModelChoice(
  CloudAiProvider provider, {
  required AiModelCatalog catalog,
  AiModelPick? pick,
  bool Function(String apiName)? canCall,
}) {
  int rank(AiModel m) => m.isRecommended ? 0 : (m.isPublic ? 1 : 2);
  final models = [
    for (final m in catalog.models)
      if (m.provider == provider && (canCall?.call(m.apiName) ?? true)) m,
  ]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.displayName.compareTo(b.displayName));
  final builtIn = builtInAiModel(provider);
  // The recommended model can be one only a newer app can call. The built-in
  // one is the next best guess, then anything public.
  final recommended =
      models.where((m) => m.isRecommended).firstOrNull ??
      models.where((m) => m.apiName == builtIn.apiName).firstOrNull ??
      models.where((m) => m.isPublic).firstOrNull ??
      builtIn;
  if (pick == null) return AiModelChoice(models: models, recommended: recommended);
  final picked = models.where((m) => m.apiName == pick.apiName).firstOrNull;
  if (picked != null) return AiModelChoice(models: models, recommended: recommended, picked: picked);
  if (!catalog.known) {
    // Not in the built-in names isn't the same as turned off: keep to it.
    final kept = AiModel(provider: provider, apiName: pick.apiName, displayName: pick.displayName);
    return AiModelChoice(models: [...models, kept], recommended: recommended, picked: kept);
  }
  return AiModelChoice(models: models, recommended: recommended, movedFrom: pick.displayName);
}
