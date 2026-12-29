import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/start_option_tile.dart';
import '../core/ai_models_provider.dart';
import '../core/ai_provider.dart';
import '../core/ai_task.dart';
import '../core/model_router_provider.dart';
import '../models/ai_import_limits.dart';
import '../models/import_list_item.dart';
import '../providers/ai_import_gate_provider.dart';
import '../providers/ai_import_history_provider.dart';
import '../providers/ai_import_intake_provider.dart';
import '../providers/ai_import_jobs_provider.dart';
import '../providers/ai_import_path_provider.dart';
import '../utils/ai_provider_info.dart';
import '../utils/import_file_check.dart';
import '../utils/import_messages.dart';
import '../widgets/ai_model_moved_notice.dart';
import '../widgets/import_list.dart';

/// Import a workout, a program or PRs from photos or PDFs, and see every import:
/// the ones running (several can at once), the ones waiting for review, and
/// what became of the rest. Reached from the "New" menus (`kAiImportAction`)
/// and the sidebar's Imports section.
///
/// The top of the screen picks the files ([AiImportIntakeNotifier]); starting
/// an import hands them to [AiImportRunsNotifier] and clears the picker for
/// the next one. Below it, "Your imports" lists [importListProvider].
///
/// Which way the files are read is [aiImportPathProvider]'s choice:
/// - **With the lifter's own key** ([ImportPath.local]): in the app, straight
///   to their provider, after a one-time notice per provider.
/// - **The hosted alpha** ([ImportPath.hosted]): uploaded and read by the `ai`
///   function. It checks first ([aiImportGateProvider]): before the first
///   import it shows the notice naming Anthropic, and when the user can't
///   start one right now it says why in place of the picker.
/// - **Neither** ([ImportPath.needsKey]): it offers the AI assistant settings.
///
/// The switch at the top says what the files hold (#251): PRs have their own
/// reading and review, so the lifter says so rather than the model guessing.
/// [forPrs] is what it starts on.
class AiImportScreen extends ConsumerStatefulWidget {
  const AiImportScreen({super.key, this.forPrs = false});

  final bool forPrs;

  @override
  ConsumerState<AiImportScreen> createState() => _AiImportScreenState();
}

class _AiImportScreenState extends ConsumerState<AiImportScreen> {
  late bool _forPrs = widget.forPrs;

  @override
  void initState() {
    super.initState();
    // So a model that was turned off is said before the next import.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refreshAiModels(ref);
    });
  }

  @override
  void didUpdateWidget(AiImportScreen old) {
    super.didUpdateWidget(old);
    if (old.forPrs != widget.forPrs) _forPrs = widget.forPrs;
  }

  @override
  Widget build(BuildContext context) {
    final path = ref.watch(aiImportPathProvider);
    final wide = !isMobile(context);
    final intake = ref.watch(aiImportIntakeProvider);
    final items = ref.watch(importListProvider);
    final hasImports = items.value?.isNotEmpty ?? false;

    // A finished, cancelled or started import can change what the caps allow.
    ref.listen(aiImportJobsProvider, (_, _) {
      if (path == ImportPath.hosted) ref.invalidate(aiImportGateProvider);
    });

    Widget composer(AiImportLimits limits, {CloudAiProvider? provider}) => _DropZone(
      enabled: wide && kImportDropSupported && !intake.isBusy,
      child: _Composer(
        state: intake,
        limits: limits,
        provider: provider,
        forPrs: _forPrs,
        wide: wide,
        firstImport: !hasImports,
        droppable: wide && kImportDropSupported,
      ),
    );

    final limits = ref.watch(aiImportIntakeLimitsProvider);
    final Widget? top;
    var showList = true;
    switch (path) {
      case ImportPath.local:
        final cloud = ref.watch(modelForTaskProvider(AiTask.import))?.cloud;
        top = switch (limits) {
          AsyncValue(value: final l?) when cloud != null => composer(l, provider: cloud),
          AsyncError() => _LoadError(onRetry: () => ref.invalidate(aiImportIntakeLimitsProvider)),
          _ => const _Loading(),
        };
      case ImportPath.hosted:
        final check = ref.watch(aiImportGateProvider);
        final l = limits.value;
        if (l != null && intake.pages.isNotEmpty) {
          // Once files are chosen, a re-check can't take them away.
          top = composer(l);
        } else if (check.value case final c? when c.reason == 'consent_required') {
          top = const _Notice();
          showList = false;
        } else if (check.value case final c? when !c.allowed) {
          top = _Refused(check: c);
        } else if (check.value != null && l != null) {
          top = composer(l);
        } else if (check.hasError || limits.hasError) {
          top = _LoadError(
            onRetry: () {
              ref.invalidate(aiImportGateProvider);
              ref.invalidate(aiImportLimitsProvider);
            },
          );
        } else {
          top = const _Loading();
        }
      case ImportPath.needsKey:
        top = const _NoKey();
      case ImportPath.unavailable:
        top = const _Unavailable();
      case null:
        top = const _Loading();
        showList = false;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Import')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 16, vertical: wide ? 24 : 16),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 920 : 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (path == ImportPath.local)
                    if (ref.watch(modelForTaskProvider(AiTask.import))?.cloud case final cloud?)
                      AiModelMovedNotice(provider: cloud, onImport: true),
                  if (top is _DropZone) ...[
                    SegmentedButton<bool>(
                      key: const Key('ai_import_type'),
                      segments: const [
                        ButtonSegment(value: false, label: Text('Program or workout')),
                        ButtonSegment(value: true, label: Text('PRs')),
                      ],
                      selected: {_forPrs},
                      showSelectedIcon: false,
                      onSelectionChanged: intake.isBusy ? null : (s) => setState(() => _forPrs = s.first),
                    ),
                    const SizedBox(height: 16),
                  ],
                  top,
                  if (showList) ...[
                    if (!hasImports && top is _DropZone && intake.pages.isEmpty) ...[
                      const SizedBox(height: 24),
                      _HowItWorks(wide: wide, forPrs: _forPrs),
                    ],
                    SizedBox(height: wide ? 32 : 24),
                    _ImportsSection(wide: wide),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
}

// -----------------------------------------------------------------------------
// Choosing files
// -----------------------------------------------------------------------------

/// Picking the next import's files. Empty, it explains what can be imported;
/// with files chosen, it lists them above the Import button.
class _Composer extends ConsumerWidget {
  const _Composer({
    required this.state,
    required this.limits,
    required this.wide,
    required this.firstImport,
    required this.forPrs,
    this.provider,
    this.droppable = false,
  });

  final ImportIntakeState state;

  /// Files can be dropped onto it (web and desktop).
  final bool droppable;
  final AiImportLimits limits;
  final bool wide;
  final bool firstImport;

  /// The files hold PRs rather than a program or workout.
  final bool forPrs;

  /// Set when the files are read in the app with this provider's key.
  final CloudAiProvider? provider;

  /// Shows the provider's one-time notice if this device hasn't yet, then
  /// starts the import.
  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final provider = this.provider;
    if (provider != null) {
      final seen = await ref.read(aiImportNoticeProvider.future);
      if (!seen.contains(provider)) {
        if (!context.mounted) return;
        final accepted = await showLocalImportNotice(context, provider, isPdf: state.isPdf);
        if (accepted != true) return;
        await ref.read(aiImportNoticeProvider.notifier).accept(provider);
      }
    }
    await ref.read(aiImportIntakeProvider.notifier).submit(requestedType: forPrs ? 'prs' : null);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final notifier = ref.read(aiImportIntakeProvider.notifier);
    final canTakePhoto = ref.watch(importFilePickerProvider).canTakePhoto;
    final editable = !state.isBusy;
    final imagesFull = state.pages.length >= limits.maxImages;
    final pdfsFull = state.pages.length >= limits.maxPdfPages;
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    // Three share a phone's width, so the stock padding would wrap "Camera".
    final pickerStyle = tokens.secondaryButtonStyle.copyWith(
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
    );
    final pickers = [
      if (canTakePhoto)
        FilledButton.icon(
          key: const Key('ai_import_take_photo'),
          style: pickerStyle,
          onPressed: editable && !state.isPdf && !imagesFull ? notifier.takePhoto : null,
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Camera'),
        ),
      FilledButton.icon(
        key: const Key('ai_import_choose_images'),
        style: pickerStyle,
        onPressed: editable && !state.isPdf && !imagesFull ? notifier.chooseImages : null,
        icon: const Icon(Icons.photo_library_outlined),
        label: const Text('Photos'),
      ),
      FilledButton.icon(
        key: const Key('ai_import_choose_pdf'),
        style: pickerStyle,
        onPressed: editable && !state.hasImages && !pdfsFull ? notifier.choosePdfs : null,
        icon: const Icon(Icons.picture_as_pdf_outlined),
        label: const Text('PDFs'),
      ),
    ];

    final model = provider == null ? null : ref.watch(aiModelChoiceProvider(provider!)).value?.current.displayName;
    final readBy = Text.rich(
      key: const Key('ai_import_limits_text'),
      TextSpan(
        style: muted,
        children: [
          TextSpan(
            text:
                'Up to ${limits.maxImages} photos, or PDFs with up to ${limits.maxPdfPages} pages in all, '
                'each up to ${formatMegabytes(limits.maxPdfBytes)}. ',
          ),
          TextSpan(text: provider == null ? 'Read by NoMoreX AI' : 'Read with ${model ?? provider!.label} · your key'),
        ],
      ),
    );
    final ownKey = provider == null
        ? Align(
            alignment: wide ? AlignmentDirectional.centerStart : Alignment.center,
            child: TextButton(
              key: const Key('ai_import_use_own_key'),
              style: TextButton.styleFrom(
                foregroundColor: palette.primaryText,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 36),
                textStyle: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500),
              ),
              onPressed: () => context.push(AppConstants.routeAiAssistant),
              child: const Text('Use your own key'),
            ),
          )
        : null;
    final error = state.error == null
        ? null
        : Text(state.error!, key: const Key('ai_import_error'), style: TextStyle(color: theme.colorScheme.error));
    final preparing = state.phase == ImportIntakePhase.preparing
        ? const LinearProgressIndicator(key: Key('ai_import_preparing'))
        : null;

    final decoration = BoxDecoration(
      color: palette.bg1,
      border: Border.all(color: state.pages.isEmpty ? palette.borderControl : palette.borderDefault),
      borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
    );

    if (state.pages.isEmpty) {
      final intro = Column(
        crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Text(
            forPrs ? 'Import your PRs' : 'Import a workout or program',
            style: theme.textTheme.titleMedium,
            textAlign: wide ? TextAlign.start : TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            '${forPrs
                    ? 'Photos of a notebook or whiteboard, a PDF, or screenshots of another app. We find each lift, its '
                          'weight and its date, and you check them before anything is saved.'
                    : "Photos of a whiteboard or a printed plan, or a coach's PDF. NoMoreX turns it into something you "
                          'can edit and log.'}'
            '${droppable ? ' Choose them, or drop them here.' : ''}',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            textAlign: wide ? TextAlign.start : TextAlign.center,
          ),
          if (wide) ...[const SizedBox(height: 8), readBy, ?ownKey],
        ],
      );
      return Container(
        key: const Key('ai_import_composer'),
        decoration: decoration,
        padding: EdgeInsets.all(wide ? 24 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                children: [
                  if (firstImport) ...[const _Sheets(), const SizedBox(width: 24)],
                  Expanded(child: intro),
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 180,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final p in pickers) Padding(padding: const EdgeInsets.only(bottom: 8), child: p)],
                    ),
                  ),
                ],
              )
            else ...[
              if (firstImport) ...[const Center(child: _Sheets()), const SizedBox(height: 16)],
              intro,
              const SizedBox(height: 16),
              Row(
                children: [
                  for (var i = 0; i < pickers.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: pickers[i]),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              DefaultTextStyle.merge(textAlign: TextAlign.center, child: readBy),
              ?ownKey,
            ],
            if (preparing != null) ...[const SizedBox(height: 12), preparing],
            if (error != null) ...[const SizedBox(height: 12), error],
          ],
        ),
      );
    }

    final count = !state.isPdf
        ? '${state.pages.length}/${limits.maxImages}'
        : state.pdfPagesKnown
        ? '${state.pdfPageTotal}/${limits.maxPdfPages} PAGES'
        : '${state.pages.length} ${state.pages.length == 1 ? 'FILE' : 'FILES'}';
    final submitting = state.phase == ImportIntakePhase.submitting;
    final import = FilledButton(
      key: const Key('ai_import_upload'),
      // The theme's buttons fill their width, which a phone wants and a desktop row doesn't.
      style: wide ? FilledButton.styleFrom(minimumSize: const Size(0, 44)) : null,
      onPressed: editable && state.pages.isNotEmpty ? () => _import(context, ref) : null,
      child: submitting
          ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Text(forPrs ? 'Find PRs in ${state.filesLabel}' : 'Import ${state.filesLabel}'),
    );
    final clear = TextButton(
      key: const Key('ai_import_clear'),
      style: wide ? TextButton.styleFrom(minimumSize: const Size(0, 44)) : null,
      onPressed: editable ? notifier.reset : null,
      child: const Text('Clear'),
    );
    return ListGroup(
      key: const Key('ai_import_composer'),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        child: Row(
          children: [
            Expanded(child: Text(forPrs ? 'New PR import' : 'New import', style: theme.textTheme.titleSmall)),
            Text(count, key: const Key('ai_import_pages_count'), style: tokens.eyebrow),
            const SizedBox(width: 4),
            TextButton(
              key: const Key('ai_import_add_more'),
              onPressed: editable && !(state.isPdf ? pdfsFull : imagesFull)
                  ? (state.isPdf ? notifier.choosePdfs : notifier.chooseImages)
                  : null,
              child: Text(state.isPdf ? 'Add PDFs' : 'Add photos'),
            ),
          ],
        ),
      ),
      children: [
        for (var i = 0; i < state.pages.length; i++)
          _PageRow(index: i, page: state.pages[i], onRemove: editable ? () => notifier.removeAt(i) : null),
        GroupableTile(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?preparing,
              // About programs, which run to weeks; a list of PRs doesn't.
              if (state.mayNotFitOneReply && !forPrs) ...[
                Row(
                  key: const Key('ai_import_long_pdf_warning'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: tokens.info),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _sizeWarning(state, readsInParts: provider != null || state.isDensePdf),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (error != null) ...[error, const SizedBox(height: 12)],
              if (wide)
                // A desktop button fits its label, at the end of the panel.
                Row(
                  children: [
                    Expanded(child: readBy),
                    const SizedBox(width: 16),
                    clear,
                    const SizedBox(width: 8),
                    import,
                  ],
                )
              else ...[
                import,
                const SizedBox(height: 4),
                clear,
                readBy,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Where dropping files works: the web and desktop. Phones pick through the
/// system pickers.
final kImportDropSupported =
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux;

/// The import panel as a drop target: files dragged over it tint it and say
/// "Drop to add", and dropped files go through the same checks as the pickers
/// ([AiImportIntakeNotifier.addDropped]).
/// Why the chosen PDFs may be too much for one reply. A dense one is read in
/// parts on either path, which takes longer. With the lifter's own key so is
/// a long one that runs out; the hosted path reads that in one reply, so it
/// may not fit at all.
String _sizeWarning(ImportIntakeState state, {required bool readsInParts}) {
  final why = state.isDensePdf
      ? 'There\'s a lot of program in ${state.pages.length == 1 ? 'this file' : 'these files'}'
      : 'Over $kLongPdfPages pages';
  return readsInParts
      ? '$why, so it may be read a few weeks at a time. That can take several minutes.'
      : '$why, so it may be too much to import in one go. If the import fails, split the file '
            'and import a few weeks at a time.';
}

class _DropZone extends ConsumerStatefulWidget {
  const _DropZone({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  ConsumerState<_DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends ConsumerState<_DropZone> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    return DropTarget(
      onDragEntered: (_) => setState(() => _over = true),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: (details) {
        setState(() => _over = false);
        ref.read(aiImportIntakeProvider.notifier).addDropped(details.files);
      },
      child: Stack(
        children: [
          widget.child,
          if (_over)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  key: const Key('ai_import_drop_hover'),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.primarySubtle,
                    border: Border.all(color: palette.primary, width: 1.5),
                    borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
                  ),
                  child: Text(
                    'Drop to add',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: palette.primaryText),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Two sheets of paper: the empty state's drawing, decoration only.
class _Sheets extends StatelessWidget {
  const _Sheets();

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    Widget sheet(List<double> lines) => Container(
      width: 52,
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: palette.bg2,
        border: Border.all(color: palette.borderDefault),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final w in lines) ...[
            FractionallySizedBox(
              widthFactor: w,
              child: Container(height: 2, color: palette.borderControl),
            ),
            const SizedBox(height: 5),
          ],
        ],
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: 88,
        height: 72,
        child: Stack(
          children: [
            Positioned(left: 4, top: 4, child: Transform.rotate(angle: -0.1, child: sheet([0.7, 1, 0.85, 1, 0.6]))),
            Positioned(left: 30, top: 0, child: sheet([0.55, 1, 1, 0.8, 1, 0.65])),
          ],
        ),
      ),
    );
  }
}

/// What happens after picking files, for someone who hasn't imported yet.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.wide, required this.forPrs});

  final bool forPrs;

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final strong = theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500);
    Widget step(IconData icon, String lead, String rest) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: NomorexTokens.of(context).palette.fg3),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(TextSpan(style: muted, children: [TextSpan(text: lead, style: strong), TextSpan(text: ' $rest')])),
        ),
      ],
    );
    final steps = [
      step(Icons.upload_outlined, 'Pick the files.', 'Start another any time; they run side by side.'),
      step(Icons.schedule, "It's read in a minute or two.", 'Progress shows below.'),
      step(Icons.check, "You review it before it's saved.", forPrs ? 'Fix lifts, weights or dates first.' : 'Fix exercises, weights or days first.'),
    ];
    return Semantics(
      container: true,
      label: 'How importing works',
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const SizedBox(width: 24),
                  Expanded(child: steps[i]),
                ],
              ],
            )
          : Column(
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  steps[i],
                ],
              ],
            ),
    );
  }
}

// -----------------------------------------------------------------------------
// Your imports
// -----------------------------------------------------------------------------

/// How many imports the list holds before it offers filters.
const kImportFiltersFrom = 8;

class _ImportsSection extends ConsumerStatefulWidget {
  const _ImportsSection({required this.wide});

  final bool wide;

  @override
  ConsumerState<_ImportsSection> createState() => _ImportsSectionState();
}

class _ImportsSectionState extends ConsumerState<_ImportsSection> {
  ImportFilter _filter = ImportFilter.all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final itemsAsync = ref.watch(importListProvider);
    final history = ref.watch(aiImportHistoryProvider).value;
    final all = itemsAsync.value ?? const <ImportListItem>[];
    final shown = all.where((i) => _filter.matches(i.state)).toList();
    final counts = {for (final f in ImportFilter.values) f: all.where((i) => f.matches(i.state)).length};

    // Filters earn their place only once the list is long enough to need them.
    final showFilters = all.length >= kImportFiltersFrom || _filter != ImportFilter.all;
    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final f in ImportFilter.values)
          if (f == ImportFilter.all || counts[f]! > 0 || _filter == f)
            ChoiceChip(
              key: Key('ai_import_filter_${f.name}'),
              // No check mark: it would widen the chip and shift the row.
              showCheckmark: false,
              label: Text(f == ImportFilter.all ? f.label : '${f.label} ${counts[f]}'),
              selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f),
            ),
      ],
    );

    final Widget body;
    if (itemsAsync.hasError && all.isEmpty) {
      body = _LoadError(
        message: "Couldn't load your imports. Check your connection and try again.",
        onRetry: () => ref.invalidate(aiImportHistoryProvider),
      );
    } else if (itemsAsync.value == null) {
      body = const _Loading();
    } else if (shown.isEmpty) {
      body = ListGroup(
        key: const Key('ai_import_list_empty'),
        children: [
          GroupableTile(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Text(
              all.isEmpty
                  ? "Nothing imported yet. Each import shows up here while it runs, and stays here once it's done."
                  : 'No imports here.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      );
    } else if (widget.wide) {
      body = ImportTable(items: shown);
    } else {
      body = ListGroup(key: const Key('ai_import_list'), children: [for (final i in shown) ImportRow(item: i)]);
    }

    return Column(
      key: const Key('ai_import_history'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Your imports', style: widget.wide ? theme.textTheme.titleLarge : theme.textTheme.titleMedium),
        if (showFilters) ...[const SizedBox(height: 10), chips],
        const SizedBox(height: 12),
        body,
        if (history != null && (history.hasMore || all.isNotEmpty)) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (history.hasMore)
                TextButton(
                  key: const Key('ai_import_load_more'),
                  onPressed: () => ref.read(aiImportHistoryProvider.notifier).loadMore(),
                  child: const Text('Show more'),
                ),
              TextButton(
                key: const Key('ai_import_show_discarded'),
                onPressed: () =>
                    ref.read(aiImportHistoryProvider.notifier).setShowDiscarded(!history.showDiscarded),
                child: Text(history.showDiscarded ? 'Hide discarded' : 'Show discarded'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One file: a thumbnail, its number and size, and a remove button. The
/// button sits in a `Row` beside the text, not in a tile's trailing slot, so
/// it stays its own semantics node.
class _PageRow extends StatelessWidget {
  const _PageRow({required this.index, required this.page, required this.onRemove});

  final int index;
  final ImportPage page;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = NomorexTokens.of(context).palette;
    final isPdf = page.type == ImportFileType.pdf;
    final label = isPdf ? (page.name ?? 'PDF ${index + 1}') : 'Page ${index + 1}';
    final pageCount = page.pdfPages;
    final details = [
      formatMegabytes(page.bytes.length),
      if (pageCount != null) '$pageCount ${pageCount == 1 ? 'page' : 'pages'}',
    ].join(' · ');

    return GroupableTile(
      key: Key('ai_import_page_$index'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(NomorexSizes.radiusSm),
            child: SizedBox.square(
              dimension: 48,
              child: isPdf
                  ? ColoredBox(color: palette.bg3, child: const Icon(Icons.picture_as_pdf_outlined))
                  : Image.memory(page.bytes, fit: BoxFit.cover, cacheWidth: 96, gaplessPlayback: true),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodyLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(
                  details,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('ai_import_remove_$index'),
            tooltip: 'Remove ${isPdf ? label : 'page ${index + 1}'}',
            onPressed: onRemove,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}


/// The one-time notice before a user's first upload. Accepting records it in
/// `ai_import_consents`; "Not now" leaves without uploading anything.
class _Notice extends ConsumerStatefulWidget {
  const _Notice();

  @override
  ConsumerState<_Notice> createState() => _NoticeState();
}

class _NoticeState extends ConsumerState<_Notice> {
  bool _saving = false;
  String? _error;

  Future<void> _accept() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(aiImportGateProvider.notifier).acceptNotice();
    } catch (e) {
      debugPrint('[ai_import] recording the notice failed: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = "Couldn't save your answer. Check your connection and try again.";
        });
      }
    }
  }

  void _decline() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppConstants.routeHome);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    return Column(
      key: const Key('ai_import_notice'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Before your first import', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        const Text(
          'Imports are read by Claude, an AI model made by Anthropic. The photos or PDF you upload are '
          'sent to Anthropic, which reads them to find the workout, program or PRs in them.',
        ),
        const SizedBox(height: 12),
        const Text(
          'Your files are deleted from NoMoreX once you save or discard the import, or after 7 days if you do '
          'neither.',
        ),
        const SizedBox(height: 12),
        const Text(
          "Only upload what you're happy to share: leave out people's faces and personal details such as "
          'names, addresses or medical notes.',
        ),
        const SizedBox(height: 12),
        const Text("AI can misread things, so you'll check everything it read before anything is saved."),
        if (_error case final error?) ...[
          const SizedBox(height: 16),
          Text(error, key: const Key('ai_import_notice_error'), style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('ai_import_notice_accept'),
          onPressed: _saving ? null : _accept,
          child: const Text('Accept and continue'),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('ai_import_notice_decline'),
          style: tokens.secondaryButtonStyle,
          onPressed: _saving ? null : _decline,
          child: const Text('Not now'),
        ),
      ],
    );
  }
}

/// Why the user can't import right now: switched off, an import already
/// running, or a cap reached (which one, and when it resets).
class _Refused extends StatelessWidget {
  const _Refused({required this.check});

  final AiImportCheck check;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NomorexTokens.of(context).palette.bg1,
        border: Border.all(color: NomorexTokens.of(context).palette.borderDefault),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
      ),
      child: Text(importCheckMessage(check), key: const Key('ai_import_refused'), style: theme.textTheme.bodyLarge),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({
    required this.onRetry,
    this.message = "Couldn't check whether you can import right now. Check your connection and try again.",
  });

  final VoidCallback onRetry;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          message,
          key: const Key('ai_import_limits_error'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

/// The one-time notice before the first import with [provider] on this
/// device. True when the lifter continues.
Future<bool?> showLocalImportNotice(BuildContext context, CloudAiProvider provider, {required bool isPdf}) {
  final files = isPdf ? 'PDFs' : 'photos';
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final theme = Theme.of(context);
      final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      return SafeArea(
        child: Padding(
          key: const Key('ai_import_local_notice'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Before your first import with ${provider.label}', style: theme.textTheme.titleLarge),
              const SizedBox(height: 14),
              Text(
                'Your $files go straight from this device to ${provider.company}\'s ${provider.label}, using your '
                "key and under your ${provider.company} account's terms. NoMoreX doesn't receive or keep them.",
                style: muted,
              ),
              if (provider == CloudAiProvider.gemini) ...[
                const SizedBox(height: 12),
                Text("On Gemini's free tier, Google may use them to improve its products.", style: muted),
              ],
              const SizedBox(height: 12),
              Text("AI can misread things, so you'll check everything it read before anything is saved.", style: muted),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: const Key('ai_import_local_notice_decline'),
                      style: NomorexTokens.of(context).secondaryButtonStyle,
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Not now'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const Key('ai_import_local_notice_accept'),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Continue'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}


/// No key yet, and the hosted alpha is off: the way in is the settings.
class _NoKey extends StatelessWidget {
  const _NoKey();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const Key('ai_import_no_key'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Icon(Icons.key_outlined, size: 32, color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Text('Add an AI key to import', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          'NoMoreX reads your photos and PDFs with an AI you choose: Gemini, Claude or ChatGPT. '
          'Gemini has a free key that takes a couple of minutes to get.',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('ai_import_set_up_key'),
          onPressed: () => context.push(AppConstants.routeAiAssistant),
          child: const Text('Set up AI assistant'),
        ),
        const SizedBox(height: 24),
        ListGroup(
          header: const ListGroupHeader(title: 'Or'),
          children: [
            StartOptionTile(
              key: const Key('ai_import_by_hand'),
              icon: Icons.add,
              title: 'Enter it by hand',
              detail: 'Start a new program or workout yourself.',
              onTap: () => context.go(AppConstants.routeTraining),
            ),
          ],
        ),
      ],
    );
  }
}

/// No key can be stored here and the hosted alpha is off. The entry points
/// are hidden then, so this is only reached by a link.
class _Unavailable extends StatelessWidget {
  const _Unavailable();

  @override
  Widget build(BuildContext context) => Text(
    "Importing isn't available on this device: it can't store an AI key safely.",
    key: const Key('ai_import_unavailable'),
    style: Theme.of(context).textTheme.bodyLarge,
  );
}
