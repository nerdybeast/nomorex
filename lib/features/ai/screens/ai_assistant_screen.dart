import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schemantic/schemantic.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/external_link.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../shell/widgets/breadcrumb_title.dart';
import '../core/ai_generate.dart';
import '../core/ai_models_provider.dart';
import '../core/ai_provider.dart';
import '../core/ai_provider_exception.dart';
import '../core/ai_settings_provider.dart';
import '../core/ai_task.dart';
import '../core/genkit_provider.dart';
import '../core/model_router_provider.dart';
import '../providers/ai_key_check_provider.dart';
import '../utils/ai_provider_info.dart';
import '../widgets/ai_model_moved_notice.dart';
import '../widgets/ai_model_picker.dart';

/// Profile → AI assistant (#186): what runs on this device, and which cloud
/// provider and model reads imports with the lifter's own key.
class AiAssistantScreen extends ConsumerStatefulWidget {
  const AiAssistantScreen({super.key});

  static const maxWidth = 640.0;

  @override
  ConsumerState<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends ConsumerState<AiAssistantScreen> {
  @override
  void initState() {
    super.initState();
    // An admin may have changed the models since they were read.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refreshAiModels(ref);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final settings = ref.watch(aiSettingsProvider);
    // Null until this build can ask the device (Stages 7 and 8).
    final checksOnDevice = ref.watch(onDeviceAvailabilityProvider) != null;
    return Scaffold(
      appBar: AppBar(title: const BreadcrumbTitle(title: 'AI assistant')),
      body: SafeArea(
        child: ListView(
          key: const Key('ai_assistant_list'),
          padding: contentPadding(context, top: 20, bottom: 40, maxWidth: AiAssistantScreen.maxWidth),
          children: [
            Text(
              'Choose who helps with names, descriptions, exercise suggestions and imports.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: tokens.palette.fg2),
            ),
            const SizedBox(height: 24),
            if (checksOnDevice) ...[const _OnDeviceGroup(), const SizedBox(height: 24)],
            switch (settings) {
              AsyncData(:final value) => _ImportsGroup(settings: value),
              AsyncError() => const _KeyStorageUnavailable(),
              _ => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
            },
            const SizedBox(height: 24),
            _SharingGroup(provider: settings.value?.activeCloud, showsOnDevice: checksOnDevice),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// On this device
// ---------------------------------------------------------------------------

class _OnDeviceGroup extends ConsumerWidget {
  const _OnDeviceGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(onDeviceAvailabilityProvider) ?? OnDeviceStatus.unsupported;
    ref.watch(appleStatusWhileOpenProvider);
    final label = onDeviceModelLabel();
    final tokens = NomorexTokens.of(context);
    final where = kIsWeb ? ' in this browser' : '';

    final (IconData icon, String title, String body, Widget? trailing, Widget? below) = switch (status.availability) {
      _ when label == null => (
        Icons.phonelink_erase_outlined,
        'No on-device model here',
        "This device can't run one, so suggestions stay hidden. Imports still work with your own key.",
        null,
        null,
      ),
      OnDeviceAvailability.ready => (
        _deviceIcon,
        label,
        'Suggests names, descriptions and exercises$where. Free and private, and it works offline.',
        const _Pill(icon: Icons.check, label: 'Ready'),
        null,
      ),
      OnDeviceAvailability.downloadable => (
        _deviceIcon,
        label,
        "Download it to get suggested names, descriptions and exercises$where, free and offline. It's a large "
            'one-time download, so use Wi-Fi.',
        null,
        const _DownloadOnDevice(),
      ),
      OnDeviceAvailability.downloading => (
        _deviceIcon,
        label,
        "Your device is downloading its on-device model. Suggestions appear when it's done.",
        null,
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(
            key: const Key('ai_on_device_progress'),
            value: status.downloadProgress,
            semanticsLabel: 'Model download',
          ),
        ),
      ),
      OnDeviceAvailability.disabled => (
        _deviceIcon,
        '$label is off',
        'Turn it on in Settings to get suggested names, descriptions and exercises.',
        null,
        null,
      ),
      OnDeviceAvailability.unsupportedLanguage => (
        _deviceIcon,
        "$label doesn't speak your language yet",
        "It doesn't support your device's language, so suggestions stay hidden. Imports still work with your own key.",
        null,
        null,
      ),
      OnDeviceAvailability.unsupported => (
        Icons.phonelink_erase_outlined,
        'No on-device model here',
        "This device can't run one, so suggestions stay hidden. Imports still work with your own key.",
        null,
        null,
      ),
    };

    return ListGroup(
      header: const ListGroupHeader(title: 'On this device'),
      children: [
        Padding(
          key: const Key('ai_on_device_status'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _IconTile(icon: icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(body, style: tokens.bodySmall),
                    ?below,
                    // Debug builds only: a real request, to check the model
                    // on a device (#189's "Done when").
                    if (kDebugMode && status.isReady) const _TryOnDevice(),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing],
            ],
          ),
        ),
        if (label != null &&
            status.availability != OnDeviceAvailability.unsupported &&
            status.availability != OnDeviceAvailability.unsupportedLanguage)
          const _SuggestionsSwitch(),
      ],
    );
  }

  static IconData get _deviceIcon => kIsWeb ? Icons.computer_outlined : Icons.smartphone_outlined;
}

/// Turns the editors' suggestions off on this device (#204: the HIG asks that
/// people can turn generative features off). Imports aren't affected.
class _SuggestionsSwitch extends ConsumerWidget {
  const _SuggestionsSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(aiSettingsProvider).value?.suggestions ?? true;
    return SwitchListTile(
      key: const Key('ai_suggestions_switch'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      title: const Text('Suggestions'),
      subtitle: const Text('Suggest names, descriptions and exercises in the editors.'),
      value: on,
      onChanged: (value) => ref.read(aiSettingsProvider.notifier).setSuggestions(value),
    );
  }
}

// ---------------------------------------------------------------------------
// Imports
// ---------------------------------------------------------------------------

class _KeyStorageUnavailable extends StatelessWidget {
  const _KeyStorageUnavailable();

  @override
  Widget build(BuildContext context) {
    return ListGroup(
      header: const ListGroupHeader(title: 'Imports'),
      children: [
        Padding(
          key: const Key('ai_key_storage_unavailable'),
          padding: const EdgeInsets.all(16),
          child: Text(
            "This device can't save API keys, so imports with your own key aren't available here. "
            'On Linux, this needs a keyring such as GNOME Keyring, unlocked.',
            style: NomorexTokens.of(context).bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Each provider's key and model, in its own box. Opening one only shows it:
/// imports keep using the provider marked "In use" until another is chosen.
class _ImportsGroup extends ConsumerStatefulWidget {
  const _ImportsGroup({required this.settings});

  final AiSettings settings;

  @override
  ConsumerState<_ImportsGroup> createState() => _ImportsGroupState();
}

class _ImportsGroupState extends ConsumerState<_ImportsGroup> {
  late CloudAiProvider? _open = widget.settings.activeCloud;

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    if (!settings.keyStorageAvailable) return const _KeyStorageUnavailable();
    final tokens = NomorexTokens.of(context);
    return ListGroup(
      header: ListGroupHeader(
        title: 'Imports',
        trailing: Text('Read with your own key', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens.fg3)),
      ),
      children: [
        for (final p in CloudAiProvider.values)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ProviderRow(
                provider: p,
                open: _open == p,
                inUse: settings.activeCloud == p,
                saved: settings.savedKeys.contains(p),
                onTap: () => setState(() => _open = _open == p ? null : p),
              ),
              if (_open == p)
                _KeyPanel(
                  key: ValueKey(p),
                  provider: p,
                  saved: settings.savedKeys.contains(p),
                  active: settings.activeCloud,
                ),
            ],
          ),
      ],
    );
  }
}

/// A provider's name row, which opens and closes its box.
class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    required this.provider,
    required this.open,
    required this.inUse,
    required this.saved,
    required this.onTap,
  });

  final CloudAiProvider provider;
  final bool open;
  final bool inUse;
  final bool saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: open,
        child: Material(
          color: inUse ? tokens.palette.primarySubtle : Colors.transparent,
          child: InkWell(
            key: Key('ai_provider_${provider.id}'),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(provider.label, style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text(provider.summary, style: tokens.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (inUse)
                    const _Pill(icon: Icons.check, label: 'In use', accent: true)
                  else if (saved)
                    const _Pill(icon: Icons.key_outlined, label: 'Key saved'),
                  const SizedBox(width: 4),
                  Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: tokens.fg3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyPanel extends ConsumerStatefulWidget {
  const _KeyPanel({super.key, required this.provider, required this.saved, required this.active});

  final CloudAiProvider provider;
  final bool saved;

  /// The provider imports use now, or null while none can run.
  final CloudAiProvider? active;

  @override
  ConsumerState<_KeyPanel> createState() => _KeyPanelState();
}

class _KeyPanelState extends ConsumerState<_KeyPanel> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  CloudAiProvider get _provider => widget.provider;

  Future<void> _remove() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove ${_provider.label} key?',
      message: widget.active == _provider
          ? "It's deleted from this device. Imports with ${_provider.label} stop until you add a key again."
          : "It's deleted from this device.",
      confirmLabel: 'Remove key',
    );
    if (confirmed) {
      _controller.clear();
      await ref.read(aiKeyCheckProvider.notifier).remove(_provider);
    }
  }

  Future<void> _openGetKey() async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await ref.read(externalLinkOpenerProvider)(_provider.getKeyUrl);
    if (!opened) {
      messenger.showSnackBar(SnackBar(content: Text("Couldn't open the link. It's at ${_provider.getKeyUrl}")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final check = ref.watch(aiKeyCheckProvider)[_provider];
    final running = check is KeyCheckRunning;
    final inUse = widget.active == _provider;
    final textTheme = Theme.of(context).textTheme;

    final getKey = TextButton.icon(
      key: const Key('ai_get_key'),
      style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
      onPressed: _openGetKey,
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.open_in_new, size: 16),
      label: Text(_provider.getKeyLabel, overflow: TextOverflow.ellipsis),
    );

    final field = widget.saved
        ? _SavedKeyField(provider: _provider)
        : TextField(
            key: const Key('ai_key_field'),
            controller: _controller,
            enabled: !running,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            style: tokens.weight,
            // Keys are long, and a stray space from a paste breaks them.
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
            decoration: InputDecoration(hintText: _provider.keyHint),
            onSubmitted: (_) => ref.read(aiKeyCheckProvider.notifier).saveAndTest(_provider, _controller.text),
          );

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('${_provider.label} API key', style: textTheme.labelLarge),
          ),
          const SizedBox(height: 6),
          field,
          const SizedBox(height: 6),
          Text(
            kIsWeb
                ? 'Saved in this browser only. NoMoreX never sees it.'
                : 'Saved on this device only. NoMoreX never sees it.',
            style: textTheme.bodySmall?.copyWith(color: tokens.fg3),
          ),
          if (widget.saved) ...[
            const SizedBox(height: 16),
            AiModelMovedNotice(provider: _provider, inUse: inUse),
            AiModelPicker(provider: _provider),
          ],
          if (check != null) ...[const SizedBox(height: 12), _CheckResult(check: check)],
          const SizedBox(height: 16),
          if (widget.saved) ...[
            if (!inUse) ...[
              FilledButton(
                key: const Key('ai_use_provider'),
                onPressed: () => ref.read(aiSettingsProvider.notifier).selectProvider(_provider),
                child: Text('Use ${_provider.label} for imports'),
              ),
              const SizedBox(height: 8),
            ],
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  key: const Key('ai_test_key'),
                  // Beside Remove key, not the full width.
                  style: tokens.secondaryButtonStyle.copyWith(
                    minimumSize: const WidgetStatePropertyAll(Size(0, NomorexSizes.controlHeightLg)),
                  ),
                  onPressed: running ? null : () => ref.read(aiKeyCheckProvider.notifier).test(_provider),
                  child: const Text('Test key'),
                ),
                TextButton(
                  key: const Key('ai_remove_key'),
                  style: TextButton.styleFrom(foregroundColor: tokens.palette.dangerText),
                  onPressed: running ? null : _remove,
                  child: const Text('Remove key'),
                ),
              ],
            ),
          ] else ...[
            FilledButton(
              key: const Key('ai_save_key'),
              onPressed: running
                  ? null
                  : () => ref.read(aiKeyCheckProvider.notifier).saveAndTest(_provider, _controller.text),
              child: const Text('Save and test key'),
            ),
            const SizedBox(height: 4),
            Center(child: getKey),
            if (widget.active case final active?)
              Text(
                'Imports keep using ${active.label} until you switch.',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: tokens.fg3),
              ),
          ],
          if (_provider == CloudAiProvider.gemini) ...[
            const SizedBox(height: 8),
            const _GeminiFreeTierNote(),
          ],
        ],
      ),
    );
  }
}

class _SavedKeyField extends ConsumerWidget {
  const _SavedKeyField({required this.provider});

  final CloudAiProvider provider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final masked = ref.watch(maskedAiKeyProvider(provider)).value ?? '••••••••••••';
    return InputDecorator(
      key: const Key('ai_saved_key'),
      decoration: const InputDecoration(enabled: false),
      child: Text(masked, style: tokens.weight.copyWith(color: tokens.palette.fg2), semanticsLabel: 'Saved key'),
    );
  }
}

class _CheckResult extends StatelessWidget {
  const _CheckResult({required this.check});

  final KeyCheck check;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final (Widget icon, String text, Color color) = switch (check) {
      KeyCheckRunning(:final waitingForNewKey) => (
        const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        waitingForNewKey
            ? "Google hasn't accepted this key yet. New keys can take a minute to start working, so NoMoreX keeps trying."
            : 'Checking the key…',
        tokens.palette.fg2,
      ),
      KeyCheckPassed(:final modelName) => (
        Icon(Icons.check, size: 16, color: tokens.palette.fg1),
        'Key works with $modelName.',
        tokens.palette.fg1,
      ),
      KeyCheckFailed(:final message) => (
        Icon(Icons.error_outline, size: 16, color: tokens.palette.dangerText),
        message,
        tokens.palette.dangerText,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Row(
        key: const Key('ai_key_check_result'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: icon),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: tokens.bodySmall.copyWith(color: color))),
        ],
      ),
    );
  }
}

class _GeminiFreeTierNote extends StatelessWidget {
  const _GeminiFreeTierNote();

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Container(
      key: const Key('ai_gemini_note'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.palette.bg0,
        border: Border.all(color: tokens.palette.borderSubtle),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: tokens.fg3),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              "On Gemini's free tier, Google may use what you send to improve its products. "
              'Use a paid key if your programs are private.',
              style: tokens.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// What gets shared
// ---------------------------------------------------------------------------

class _SharingGroup extends StatelessWidget {
  const _SharingGroup({required this.provider, required this.showsOnDevice});

  final CloudAiProvider? provider;
  final bool showsOnDevice;

  @override
  Widget build(BuildContext context) {
    final p = provider;
    // What the import prompt sends: the files, and the exercise names it
    // matches against (the lifter's catalog).
    final importBody = p == null
        ? 'The photos or PDFs you pick and the names in your exercise list go straight from this device to '
              'the provider you choose. Never your PRs, logged sets, name or email.'
        : 'The photos or PDFs you pick and the names in your exercise list go straight from this device to '
              '${p.company}. Never your PRs, logged sets, name or email.';
    return ListGroup(
      header: const ListGroupHeader(title: 'What gets shared'),
      children: [
        if (showsOnDevice)
          const _ShareRow(
            icon: Icons.smartphone_outlined,
            title: 'Suggestions on this device',
            body: 'Nothing leaves your device.',
          ),
        _ShareRow(
          key: const Key('ai_sharing_imports'),
          icon: Icons.cloud_outlined,
          title: p == null ? 'Imports with your own key' : 'Imports with ${p.label}',
          body: importBody,
        ),
      ],
    );
  }
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({super.key, required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _IconTile(icon: icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(body, style: NomorexTokens.of(context).bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: palette.bg2,
        border: Border.all(color: palette.borderSubtle),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
      ),
      child: Icon(icon, size: 18, color: palette.fg2),
    );
  }
}

/// A small outlined status marker ("Ready", "Key saved"), or an accented one
/// for the provider in use. Not a button.
class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, this.accent = false});

  final IconData icon;
  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border.all(color: accent ? tokens.palette.primaryBorder : tokens.palette.borderDefault),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accent ? tokens.palette.primaryText : tokens.palette.fg2),
          const SizedBox(width: 4),
          Text(
            label,
            style: tokens.bodySmall.copyWith(fontSize: 12, height: 1, color: accent ? tokens.palette.primaryText : null),
          ),
        ],
      ),
    );
  }
}

/// Debug builds only: asks the on-device model for a workout name as
/// structured output, and shows the reply, its token counts and the time.
class _TryOnDevice extends ConsumerStatefulWidget {
  const _TryOnDevice();

  @override
  ConsumerState<_TryOnDevice> createState() => _TryOnDeviceState();
}

class _TryOnDeviceState extends ConsumerState<_TryOnDevice> {
  bool _running = false;
  String? _result;

  static final _titleSchema = SchemanticType.from<Map<String, dynamic>>(
    jsonSchema: {
      'type': 'object',
      'properties': {
        'title': {'type': 'string', 'description': 'A short workout name, at most 40 characters'},
      },
      'required': ['title'],
    },
    parse: (json) => Map<String, dynamic>.from(json as Map),
  );

  Future<void> _run() async {
    setState(() {
      _running = true;
      _result = null;
    });
    final route = ref.read(modelForTaskProvider(AiTask.suggestTitle));
    final watch = Stopwatch()..start();
    String result;
    try {
      if (route == null) throw AiProviderException(AiErrorCode.unavailable);
      final ai = await ref.read(genkitProvider.future);
      final reply = await generateWithRoute(
        ai,
        route,
        system: 'You name strength training workouts.',
        prompt: 'Name this workout: Back Squat 5x5 @ 80%, Romanian Deadlift 3x8, Walking Lunge 3x12.',
        outputSchema: _titleSchema,
        // Room for a JSON reply: at 64 a structured answer was often cut off.
        config: {'maxOutputTokens': 256},
      );
      final usage = reply.usage;
      result =
          '${reply.output} · ${usage?.inputTokens ?? '?'} in / ${usage?.outputTokens ?? '?'} out · '
          '${watch.elapsedMilliseconds} ms';
    } on AiProviderException catch (e) {
      result = '${e.message} (${e.code.name}: ${e.cause})';
    }
    if (mounted) {
      setState(() {
        _running = false;
        _result = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            key: const Key('ai_on_device_try'),
            onPressed: _running ? null : _run,
            child: Text(_running ? 'Asking…' : 'Try it (debug)'),
          ),
          if (_result case final result?)
            SelectableText(result, key: const Key('ai_on_device_try_result'), style: NomorexTokens.of(context).bodySmall),
        ],
      ),
    );
  }
}

/// Starts the on-device model download (Android and Chrome), which the lifter
/// chooses because it's several GB. Shows why the last try failed.
class _DownloadOnDevice extends ConsumerWidget {
  const _DownloadOnDevice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final download = ref.watch(onDeviceDownloadProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton.icon(
            key: const Key('ai_on_device_download'),
            style: NomorexTokens.of(context).secondaryButtonStyle,
            onPressed: download.running ? null : () => ref.read(onDeviceDownloadProvider.notifier).start(),
            icon: const Icon(Icons.download_outlined),
            label: const Text('Download'),
          ),
          if (download.error case final error?) ...[
            const SizedBox(height: 6),
            Text(
              error,
              key: const Key('ai_on_device_download_error'),
              style: NomorexTokens.of(context).bodySmall.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}
