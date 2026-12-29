import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/toggle_card.dart';
import '../../ai/core/ai_key_store.dart';
import '../../ai/core/ai_provider.dart';
import '../../ai/core/ai_provider_exception.dart';
import '../../ai/core/ai_settings_provider.dart';
import '../../ai/providers/ai_key_check_provider.dart';
import '../../ai/utils/ai_provider_info.dart';
import '../models/admin_ai_model.dart';
import '../providers/admin_ai_models_provider.dart';
import '../utils/admin_error.dart';
import '../widgets/admin_gate.dart';

/// Adds an AI model (no [modelId]) or edits one. The API name can't be
/// changed once it's added: a typo is fixed by deleting and adding again.
class AdminAiModelScreen extends ConsumerWidget {
  const AdminAiModelScreen({super.key, this.modelId});

  final String? modelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final models = ref.watch(adminAiModelsProvider);
    final model = models.value?.where((m) => m.id == modelId).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(modelId == null ? 'Add model' : model?.displayName ?? 'AI model')),
      body: AdminGate(
        child: SafeArea(
          child: models.whenLoaded(
            data: (models) => modelId != null && model == null
                ? Center(
                    child: Text('That model no longer exists.', style: NomorexTokens.of(context).bodySmall),
                  )
                : _ModelForm(key: ValueKey(modelId), model: model, models: models),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => LoadFailureView(
              title: "Couldn't load the AI models",
              retrying: models.retrying,
              onRetry: () => ref.invalidate(adminAiModelsProvider),
            ),
          ),
        ),
      ),
    );
  }
}

/// How the last Test model went; null [error] means it worked.
typedef _TestResult = ({String? error});

class _ModelForm extends ConsumerStatefulWidget {
  const _ModelForm({super.key, required this.model, required this.models});

  final AdminAiModel? model;
  final List<AdminAiModel> models;

  @override
  ConsumerState<_ModelForm> createState() => _ModelFormState();
}

class _ModelFormState extends ConsumerState<_ModelForm> {
  /// The limits `ai_models` has.
  static const _maxDisplayName = 60;
  static const _maxNote = 140;
  static final _apiNamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]{0,99}$');

  late final _apiName = TextEditingController(text: widget.model?.apiName ?? '');
  late final _displayName = TextEditingController(text: widget.model?.displayName ?? '');
  late final _note = TextEditingController(text: widget.model?.note ?? '');
  late var _provider = widget.model?.provider ?? CloudAiProvider.values.first;
  late var _audience = widget.model?.audience ?? AiModelAudience.testers;
  late var _recommended = widget.model?.isRecommended ?? false;

  bool _submitted = false;
  bool _testing = false;
  _TestResult? _test;
  String? _error;

  bool get _isEdit => widget.model != null;

  /// Already the recommended model, so it can't be turned off, limited,
  /// un-recommended or deleted. The server refuses it too.
  bool get _locked => widget.model?.isRecommended ?? false;

  String get _name => _apiName.text.trim();

  @override
  void dispose() {
    _apiName.dispose();
    _displayName.dispose();
    _note.dispose();
    super.dispose();
  }

  /// A test only counts for the name it was run on.
  void _nameChanged() => setState(() {
    _test = null;
    _testing = false;
  });

  String? get _apiNameError {
    if (_isEdit) return null;
    if (_name.isEmpty) return 'Enter the API name';
    if (!_apiNamePattern.hasMatch(_name)) return 'Only letters, numbers, dots, dashes, colons and underscores';
    if (widget.models.any((m) => m.provider == _provider && m.apiName == _name)) return "It's already in the list";
    return null;
  }

  String? get _displayNameError {
    final name = _displayName.text.trim();
    if (name.isEmpty) return 'Enter a display name';
    if (name.length > _maxDisplayName) return 'Keep it to $_maxDisplayName characters';
    return null;
  }

  String? get _noteError => _note.text.trim().length > _maxNote ? 'Keep it to $_maxNote characters' : null;

  Future<void> _runTest() async {
    final provider = _provider;
    final name = _name;
    if (_apiNameError case final error? when !error.startsWith("It's already")) {
      setState(() => _test = (error: _name.isEmpty ? 'Enter the API name first.' : '$error.'));
      return;
    }
    setState(() {
      _testing = true;
      _test = null;
    });
    String? error;
    try {
      final key = await ref.read(aiKeyStoreProvider).read(provider);
      if (key == null) throw AiProviderException(AiErrorCode.invalidKey, provider: provider);
      await ref.read(aiModelCheckerProvider)(provider, key, name);
    } on AiProviderException catch (e) {
      error = e.code == AiErrorCode.modelNotFound
          ? "${provider.company} doesn't know this name, or your account can't use it. "
                'Check the spelling and test again.'
          : e.message;
    } on KeyStorageUnavailableException {
      error = "This device couldn't read the saved key.";
    }
    // The name or provider changed while it ran.
    if (!mounted || provider != _provider || name != _name) return;
    setState(() {
      _testing = false;
      _test = (error: error);
    });
  }

  /// What the model is called in the confirmations.
  String get _title => _displayName.text.trim();

  /// Where people who picked this model end up.
  String _movesTo(String who) {
    final next = widget.models.where((m) => m.provider == _provider && m.isRecommended).firstOrNull;
    return '$who who picked it move to Recommended${next == null ? '' : ' (${next.displayName})'}. '
        "They're told in AI assistant and before their next import.";
  }

  String get _pickers => widget.model?.audience == AiModelAudience.everyone ? 'Lifters' : 'Testers';

  /// Asks before a change that affects who can use the model.
  Future<bool> _confirmAudience() async {
    final old = widget.model?.audience;
    if (_audience == old) return true;
    return switch (_audience) {
      AiModelAudience.everyone => showConfirmDialog(
        context,
        title: 'Make $_title available to everyone?',
        message: 'Every lifter with a ${_provider.label} key will be able to pick it.',
        confirmLabel: 'Make available',
        destructive: false,
      ),
      AiModelAudience.testers when old == AiModelAudience.everyone => showConfirmDialog(
        context,
        title: 'Limit $_title to testers?',
        message: 'Only admins and testers can pick it. ${_movesTo('Lifters')}',
        confirmLabel: 'Limit',
      ),
      AiModelAudience.off when old != null => showConfirmDialog(
        context,
        title: 'Turn off $_title?',
        message: 'Nobody can use it, testers included. ${_movesTo(_pickers)} Imports already being read will finish.',
        confirmLabel: 'Turn off',
      ),
      _ => true,
    };
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    if (_apiNameError != null || _displayNameError != null || _noteError != null) return;
    if (!await _confirmAudience() || !mounted) return;
    final actions = ref.read(adminAiModelActionsProvider.notifier);
    final model = widget.model;
    await _finish(
      () => model == null
          ? actions.create(
              provider: _provider,
              apiName: _name,
              displayName: _title,
              note: _note.text.trim(),
              audience: _audience,
              recommended: _recommended,
            )
          : actions.edit(
              model.id,
              displayName: _title,
              note: _note.text.trim(),
              audience: _audience,
              recommended: _recommended,
            ),
      model == null ? 'Added $_title.' : 'Saved $_title.',
    );
  }

  Future<void> _delete() async {
    final model = widget.model!;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete ${model.displayName}?',
      message: model.audience == AiModelAudience.off
          ? "It's removed from the list. You can add it again later."
          : '${_movesTo(_pickers)} To hide it for now, turn it off instead.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    await _finish(
      () => ref.read(adminAiModelActionsProvider.notifier).delete(model.id),
      'Deleted ${model.displayName}.',
    );
  }

  /// Runs a change, then goes back to the list; a failure stays on the form.
  Future<void> _finish(Future<void> Function() change, String done) async {
    setState(() => _error = null);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await change();
    } catch (e) {
      if (mounted) setState(() => _error = adminErrorMessage(e));
      return;
    }
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(done)));
    context.canPop() ? context.pop() : context.go(AppConstants.routeAdminAiModels);
  }

  @override
  Widget build(BuildContext context) {
    // Also keeps the auto-disposed notifier alive while a save is in flight.
    final saving = ref.watch(adminAiModelActionsProvider).isLoading;
    final tokens = NomorexTokens.of(context);
    final theme = Theme.of(context);
    final callable = _name.isEmpty || (ref.watch(aiModelCallableProvider(_provider, _name)).value ?? true);
    final error = _error;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: contentPadding(context, maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_locked) ...[
                  _Note(
                    key: const Key('admin_ai_model_locked'),
                    title: 'This is the recommended ${_provider.label} model.',
                    body: 'It stays on for everyone until you recommend another one.',
                  ),
                  const SizedBox(height: 20),
                ],
                if (!_isEdit) ...[
                  Text('Provider', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SegmentedButton<CloudAiProvider>(
                    key: const Key('admin_ai_model_provider'),
                    showSelectedIcon: false,
                    segments: [
                      for (final p in CloudAiProvider.values) ButtonSegment(value: p, label: Text(p.label)),
                    ],
                    selected: {_provider},
                    onSelectionChanged: (s) {
                      _provider = s.first;
                      _nameChanged();
                    },
                  ),
                  const SizedBox(height: 20),
                ],
                TextField(
                  key: const Key('admin_ai_model_api_name'),
                  controller: _apiName,
                  readOnly: _isEdit,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: tokens.weight.copyWith(color: _isEdit ? tokens.fg2 : null),
                  decoration: InputDecoration(
                    labelText: _isEdit ? '${_provider.label} API name' : 'API name',
                    helperText: _locked
                        ? "Can't be changed."
                        : _isEdit
                        ? "Can't be changed. To fix a typo, delete the model and add it again."
                        : 'Exactly as ${_provider.company} writes it.',
                    helperMaxLines: 2,
                    errorText: _submitted ? _apiNameError : null,
                  ),
                  onChanged: (_) => _nameChanged(),
                ),
                const SizedBox(height: 12),
                if (callable)
                  _TestModel(provider: _provider, running: _testing, result: _test, onTest: _runTest)
                else
                  const _Note(
                    key: Key('admin_ai_model_not_callable'),
                    title: "This version of the app can't use this model.",
                    body: 'You can add it, but it stays hidden until an app update supports it.',
                  ),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('admin_ai_model_display_name'),
                  controller: _displayName,
                  decoration: InputDecoration(
                    labelText: 'Display name',
                    errorText: _submitted ? _displayNameError : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('admin_ai_model_note'),
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Note for lifters (optional)',
                    helperText: 'Shown under the name when they choose a model.',
                    errorText: _submitted ? _noteError : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 20),
                Text('Who can use it', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<AiModelAudience>(
                  key: const Key('admin_ai_model_audience'),
                  showSelectedIcon: false,
                  segments: [
                    for (final a in AiModelAudience.values) ButtonSegment(value: a, label: Text(a.label)),
                  ],
                  selected: {_audience},
                  onSelectionChanged: _locked
                      ? null
                      : (s) => setState(() {
                          _audience = s.first;
                          _recommended = false;
                        }),
                ),
                if (!_locked) ...[
                  const SizedBox(height: 6),
                  Text(
                    switch (_audience) {
                      AiModelAudience.off => 'Nobody can pick it, testers included.',
                      AiModelAudience.testers => 'Only admins and testers can pick it.',
                      AiModelAudience.everyone => 'Every lifter with a ${_provider.label} key can pick it.',
                    },
                    style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3),
                  ),
                ],
                const SizedBox(height: 20),
                ToggleCard(
                  key: const Key('admin_ai_model_recommended'),
                  title: 'Recommended',
                  subtitle: _locked
                      ? "Used by anyone who hasn't picked a model."
                      : _audience == AiModelAudience.everyone
                      ? "Replaces the current one for anyone who hasn't picked a model."
                      : 'Make it available to everyone first.',
                  value: _recommended,
                  onChanged: _locked || _audience != AiModelAudience.everyone
                      ? null
                      : (value) => setState(() => _recommended = value),
                ),
                if (_isEdit && !_locked) ...[
                  const SizedBox(height: 12),
                  TextButton(
                    key: const Key('admin_ai_model_delete'),
                    style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                    onPressed: saving ? null : _delete,
                    child: const Text('Delete model'),
                  ),
                ],
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: tokens.palette.borderSubtle))),
          child: Padding(
            padding: contentPadding(context, top: 12, bottom: 12, maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      key: const Key('admin_ai_model_error'),
                      style: tokens.bodySmall.copyWith(color: theme.colorScheme.error),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  key: const Key('admin_ai_model_save'),
                  onPressed: saving ? null : _save,
                  child: Text(_isEdit ? 'Save' : 'Add model'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The Test model button and what came of it. It runs on the admin's own key,
/// so without one it points to where a key is added.
class _TestModel extends ConsumerWidget {
  const _TestModel({required this.provider, required this.running, required this.result, required this.onTest});

  final CloudAiProvider provider;
  final bool running;
  final _TestResult? result;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final theme = Theme.of(context);
    final caption = theme.textTheme.bodySmall?.copyWith(color: tokens.fg3);
    // Until the settings load, assume a key: testing without one says so.
    final hasKey = ref.watch(aiSettingsProvider).value?.savedKeys.contains(provider) ?? true;
    if (!hasKey) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "To test it, add a ${provider.label} key on this device first.",
            key: const Key('admin_ai_model_no_key'),
            style: caption,
          ),
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => context.push(AppConstants.routeAiAssistant),
            child: const Text('Open AI assistant'),
          ),
        ],
      );
    }
    final result = this.result;
    final failed = result?.error != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          key: const Key('admin_ai_model_test'),
          style: tokens.secondaryButtonStyle,
          onPressed: running ? null : onTest,
          child: Text(running ? 'Testing…' : 'Test model'),
        ),
        const SizedBox(height: 8),
        if (result == null)
          Text('Sends one tiny request with the ${provider.label} key saved on this device.', style: caption)
        else
          Semantics(
            liveRegion: true,
            child: Row(
              key: const Key('admin_ai_model_test_result'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  failed ? Icons.error_outline : Icons.check,
                  size: 18,
                  color: failed ? theme.colorScheme.error : tokens.palette.fg1,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    result.error ?? 'Works with your ${provider.label} key.',
                    style: tokens.bodySmall.copyWith(color: failed ? theme.colorScheme.error : tokens.palette.fg1),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// An orange card for something the admin should know before changing the form.
class _Note extends StatelessWidget {
  const _Note({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: tokens.palette.primarySubtle,
        border: Border.all(color: tokens.palette.primaryBorder),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 2),
          Text(body, style: tokens.bodySmall.copyWith(color: tokens.palette.fg1)),
        ],
      ),
    );
  }
}
