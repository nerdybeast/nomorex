import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/list_group.dart';
import '../models/ai_import_job.dart';
import '../models/import_list_item.dart';
import '../providers/ai_import_jobs_provider.dart';
import '../providers/ai_import_runs_provider.dart';

/// The square at the start of an import's row: a spinner while it runs,
/// then a mark for where it ended up.
class ImportStatusTile extends StatelessWidget {
  const ImportStatusTile({super.key, required this.state, this.size = 32, this.isPrs = false});

  final ImportItemState state;

  /// A PR import ready for review is marked with the PR trophy.
  final bool isPrs;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    final (Color background, Color border, Color fg) = switch (state) {
      ImportItemState.ready => (palette.primarySubtle, palette.primaryBorder, palette.primaryText),
      ImportItemState.failed => (palette.dangerSubtle, palette.dangerSubtle, palette.dangerText),
      ImportItemState.cancelled || ImportItemState.stopped || ImportItemState.discarded => (
        palette.bg1,
        palette.borderDefault,
        palette.fg3,
      ),
      _ => (palette.bg2, palette.borderDefault, palette.fg2),
    };
    final iconSize = size * 0.56;
    final Widget mark = switch (state) {
      ImportItemState.reading => SizedBox.square(
        dimension: size * 0.55,
        child: CircularProgressIndicator(strokeWidth: 2, color: palette.primary),
      ),
      ImportItemState.uploading => Icon(Icons.upload_outlined, size: iconSize, color: fg),
      ImportItemState.ready => Icon(isPrs ? Icons.emoji_events_outlined : Icons.checklist, size: iconSize, color: fg),
      ImportItemState.saved => Icon(Icons.check, size: iconSize, color: fg),
      ImportItemState.failed => Icon(Icons.error_outline, size: iconSize, color: fg),
      ImportItemState.cancelled || ImportItemState.discarded => Icon(Icons.block, size: iconSize, color: fg),
      ImportItemState.stopped => Icon(Icons.pause_circle_outline, size: iconSize, color: fg),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
      ),
      child: mark,
    );
  }
}

/// The colour of an import's status line.
Color importStatusColor(BuildContext context, ImportItemState state) {
  final palette = NomorexTokens.of(context).palette;
  return switch (state) {
    ImportItemState.ready => palette.primaryText,
    ImportItemState.failed => palette.dangerText,
    _ => palette.fg2,
  };
}

/// How long a read usually takes, for the status line ("usually 1–2 min").
const kImportUsualRead = Duration(minutes: 2);

/// An import's status line. While the model reads, it says how long that
/// usually takes, and once that's passed, that it's taking longer: no
/// stopwatch to watch. A failure adds its reason when [withReason].
class ImportStatusText extends StatefulWidget {
  const ImportStatusText({super.key, required this.item, this.style, this.withReason = false, this.maxLines = 2});

  final ImportListItem item;
  final TextStyle? style;
  final bool withReason;
  final int maxLines;

  @override
  State<ImportStatusText> createState() => _ImportStatusTextState();
}

class _ImportStatusTextState extends State<ImportStatusText> {
  Timer? _tick;

  bool get _reading => widget.item.state == ImportItemState.reading && widget.item.run?.phase != ImportRunPhase.saving;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(ImportStatusText old) {
    super.didUpdateWidget(old);
    _schedule();
  }

  /// Rebuilds once, when the usual time runs out.
  void _schedule() {
    _tick?.cancel();
    _tick = null;
    if (!_reading) return;
    final left = kImportUsualRead - DateTime.now().difference(_since);
    if (left.isNegative) return;
    _tick = Timer(left + const Duration(milliseconds: 50), () {
      if (mounted) setState(() {});
    });
  }

  DateTime get _since => widget.item.run?.startedAt ?? widget.item.startedAt;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final tokens = NomorexTokens.of(context);
    final style = (widget.style ?? tokens.bodySmall).copyWith(
      color: importStatusColor(context, item.state),
      fontWeight: item.state == ImportItemState.ready ? FontWeight.w500 : null,
    );
    final text = switch (item.state) {
      _ when _reading => DateTime.now().difference(_since) < kImportUsualRead
          ? '${item.statusLabel} · usually 1–2 min'
          : '${item.statusLabel} · taking longer than usual',
      ImportItemState.failed when widget.withReason && item.failureMessage != null =>
        '${item.statusLabel}: ${item.failureMessage}',
      _ => item.statusLabel,
    };
    return Text(
      text,
      key: Key('ai_import_row_status_${item.importId}'),
      style: style,
      maxLines: widget.maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

// -----------------------------------------------------------------------------
// Actions
// -----------------------------------------------------------------------------

/// Opens what an import leads to: its review when ready, what it was saved as
/// once saved, and why it stopped otherwise.
void openImport(BuildContext context, WidgetRef ref, ImportListItem item) {
  switch (item.state) {
    case ImportItemState.ready when item.jobId != null:
      context.push(AppConstants.routeAiImportReview(item.jobId!));
    case ImportItemState.saved when item.isPrs:
      context.go(AppConstants.routePrs);
    case ImportItemState.saved when item.savedProgramId != null:
      context.push(AppConstants.routeProgramDetail(item.savedProgramId!));
    case ImportItemState.saved when item.savedWorkoutId != null:
      context.push(AppConstants.routeWorkoutDetail(item.savedWorkoutId!));
    case final state when state.didntFinish || state.isRunning:
      showImportDetails(context, ref, item);
    default:
      break;
  }
}

Future<void> cancelImport(BuildContext context, WidgetRef ref, ImportListItem item) async {
  try {
    await ref.read(aiImportRunsProvider.notifier).cancel(item.importId, jobId: item.jobId);
  } catch (e) {
    debugPrint('[ai_import] cancel failed: $e');
    if (context.mounted) _snack(context, "Couldn't cancel the import. Check your connection and try again.");
  }
}

Future<void> tryImportAgain(BuildContext context, WidgetRef ref, ImportListItem item) async {
  final error = await ref.read(aiImportRunsProvider.notifier).tryAgain(item.importId, job: item.job);
  if (error != null && context.mounted) _snack(context, error);
}

/// Reads files that had no PRs again, as a program or workout this time.
Future<void> readImportAsTraining(BuildContext context, WidgetRef ref, ImportListItem item) async {
  final error = await ref.read(aiImportRunsProvider.notifier).readAsTraining(item.importId, item.job!);
  if (error != null && context.mounted) _snack(context, error);
}

/// Discards an import, asking first when it was read and is waiting for
/// review. A run that never got a job is just forgotten.
Future<void> discardImport(BuildContext context, WidgetRef ref, ImportListItem item) async {
  if (item.state == ImportItemState.ready) {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Discard this import?',
      message: "What was read is deleted and nothing is saved. The import it used isn't given back.",
      confirmLabel: 'Discard',
    );
    if (!confirmed) return;
  }
  final jobId = item.jobId;
  if (jobId == null) {
    ref.read(aiImportRunsProvider.notifier).dismiss(item.importId);
    return;
  }
  try {
    await ref.read(aiImportJobsProvider.notifier).discard(jobId, importId: item.importId);
  } catch (e) {
    debugPrint('[ai_import] discard failed: $e');
    if (context.mounted) _snack(context, "Couldn't discard the import. Check your connection and try again.");
  }
}

/// Why an import didn't finish, and what can be done about it.
Future<void> showImportDetails(BuildContext context, WidgetRef ref, ImportListItem item) {
  final failure = item.run?.failure ?? ref.read(aiImportRunsProvider.notifier).failures[item.importId];
  final code = item.job?.failureCode;
  final checkKey =
      failure?.action == ImportFailureAction.checkKey ||
      failure?.action == ImportFailureAction.switchProvider ||
      failure?.action == ImportFailureAction.changeModel ||
      code == 'key_refused' ||
      code == 'quota';
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final tokens = NomorexTokens.of(sheetContext);
      return SafeArea(
        child: Padding(
          key: const Key('ai_import_details'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(item.noPrsFound ? item.statusLabel : failure?.title ?? item.statusLabel, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                '${item.name} · read by ${item.readBy}',
                key: const Key('ai_import_details_read_by'),
                style: tokens.bodySmall.copyWith(color: tokens.palette.fg3),
              ),
              const SizedBox(height: 12),
              Text(
                (item.noPrsFound ? kNoPrsFoundMessage : null) ??
                    failure?.message ??
                    item.failureMessage ??
                    switch (item.state) {
                      ImportItemState.cancelled => 'You stopped this import. Its files are kept for 7 days.',
                      ImportItemState.uploading || ImportItemState.reading =>
                        item.isHosted
                            ? "NoMoreX AI is reading it. You can leave this screen; you'll be told when it's ready."
                            : 'Keep NoMoreX open until it finishes.',
                      _ => '',
                    },
                key: const Key('ai_import_details_message'),
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (item.state.didntFinish && !item.isHosted && !item.filesHere) ...[
                const SizedBox(height: 8),
                Text(
                  "This device doesn't have the files, so it can't read them again.",
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 20),
              if (checkKey) ...[
                FilledButton(
                  key: const Key('ai_import_details_check_key'),
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    context.push(AppConstants.routeAiAssistant);
                  },
                  child: const Text('Open AI assistant settings'),
                ),
                const SizedBox(height: 8),
              ],
              if (item.canTryAgain && item.noPrsFound) ...[
                FilledButton(
                  key: const Key('ai_import_details_read_as_training'),
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    readImportAsTraining(context, ref, item);
                  },
                  child: const Text('Read as a program or workout'),
                ),
                const SizedBox(height: 8),
              ] else if (item.canTryAgain) ...[
                FilledButton.icon(
                  key: const Key('ai_import_details_try_again'),
                  style: checkKey ? tokens.secondaryButtonStyle : null,
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    tryImportAgain(context, ref, item);
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
                const SizedBox(height: 8),
              ],
              if (item.canCancel)
                FilledButton(
                  key: const Key('ai_import_details_cancel'),
                  style: tokens.secondaryButtonStyle,
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    cancelImport(context, ref, item);
                  },
                  child: const Text('Cancel import'),
                ),
              if (item.canDiscard)
              FilledButton(
                key: const Key('ai_import_details_discard'),
                style: tokens.secondaryButtonStyle,
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  discardImport(context, ref, item);
                },
                child: const Text('Discard'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));

// -----------------------------------------------------------------------------
// Rows
// -----------------------------------------------------------------------------

/// The action at the end of an import's row, beside it rather than inside
/// the tappable part, so it's its own semantics node. All are text actions,
/// so they line up; Review, the one that needs the lifter, takes the accent.
class _RowAction extends ConsumerWidget {
  const _RowAction({required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = NomorexTokens.of(context).palette;
    final key = Key('ai_import_row_action_${item.importId}');
    TextButton action(String label, VoidCallback onPressed, {bool accent = false}) => TextButton(
      key: key,
      style: accent
          ? TextButton.styleFrom(foregroundColor: palette.primaryText, textStyle: const TextStyle(fontWeight: FontWeight.w600))
          : null,
      onPressed: onPressed,
      child: Text(label),
    );
    return switch (item.state) {
      _ when item.canCancel => action('Cancel', () => cancelImport(context, ref, item)),
      ImportItemState.ready => action('Review', () => openImport(context, ref, item), accent: true),
      ImportItemState.saved when item.isPrs || item.savedProgramId != null || item.savedWorkoutId != null => action(
        'Open',
        () => openImport(context, ref, item),
      ),
      final state when state.didntFinish && item.canTryAgain && !item.noPrsFound => action('Try again', () => tryImportAgain(context, ref, item)),
      final state when state.didntFinish => action('Details', () => showImportDetails(context, ref, item)),
      _ => const SizedBox.shrink(),
    };
  }
}

/// Upload progress, the one stage with real progress to show.
class _UploadBar extends StatelessWidget {
  const _UploadBar({required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: item.uploadProgress,
        minHeight: 4,
        color: palette.fg2,
        backgroundColor: palette.bg3,
      ),
    );
  }
}

/// The first photo of an import still on this device, with its status as a
/// badge, so imports running side by side can be told apart at a glance.
/// Without a photo, the status tile alone.
class ImportLeading extends StatelessWidget {
  const ImportLeading({super.key, required this.item, this.size = 36});

  final ImportListItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final photo = item.run?.pages.where((p) => p.type.isImage).firstOrNull;
    if (photo == null) return ImportStatusTile(state: item.state, size: size, isPrs: item.isPrs);
    final palette = NomorexTokens.of(context).palette;
    return SizedBox.square(
      dimension: size + 4,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
            child: SizedBox.square(
              dimension: size,
              child: Image.memory(photo.bytes, fit: BoxFit.cover, cacheWidth: (size * 2).round(), gaplessPlayback: true),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(NomorexSizes.radiusSm + 2),
                border: Border.all(color: palette.bg1, width: 2),
              ),
              child: ImportStatusTile(state: item.state, size: 20, isPrs: item.isPrs),
            ),
          ),
        ],
      ),
    );
  }
}

bool _opens(ImportListItem item) =>
    item.state == ImportItemState.ready ||
    item.state == ImportItemState.saved ||
    item.state.didntFinish ||
    item.state.isRunning;

/// One import on a phone: status, name and status line, upload progress, and
/// its action beside it.
class ImportRow extends ConsumerWidget {
  const ImportRow({super.key, required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return GroupableTile(
      key: Key('ai_import_row_${item.importId}'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: _opens(item) ? () => openImport(context, ref, item) : null,
              borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
              child: Row(
                children: [
                  ImportLeading(item: item, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          item.name,
                          style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        ImportStatusText(item: item, withReason: true),
                        if (item.state == ImportItemState.uploading) ...[
                          const SizedBox(height: 6),
                          _UploadBar(item: item),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _RowAction(item: item),
        ],
      ),
    );
  }
}

/// The desktop table's columns, shared by its header and rows.
const _wideColumns = (status: 260.0, started: 120.0, action: 104.0);

/// The desktop table: import, status, when it started. Who read it is in
/// the row's details.
class ImportTable extends StatelessWidget {
  const ImportTable({super.key, required this.items});

  final List<ImportListItem> items;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    Widget head(String text, {double? width}) {
      final label = Text(text.toUpperCase(), style: tokens.eyebrow);
      return width == null ? Expanded(child: label) : SizedBox(width: width, child: label);
    }

    return ListGroup(
      key: const Key('ai_import_table'),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            const SizedBox(width: 52),
            head('Import'),
            const SizedBox(width: 12),
            head('Status', width: _wideColumns.status),
            const SizedBox(width: 12),
            head('Started', width: _wideColumns.started),
            SizedBox(width: _wideColumns.action),
          ],
        ),
      ),
      children: [for (final item in items) _TableRow(key: Key('ai_import_row_${item.importId}'), item: item)],
    );
  }
}

class _TableRow extends ConsumerWidget {
  const _TableRow({super.key, required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final muted = tokens.bodySmall.copyWith(color: tokens.palette.fg2);
    final detail = switch (item) {
      _ when item.state == ImportItemState.failed || item.state == ImportItemState.stopped => item.failureMessage,
      _ when item.type == 'program' => 'Program',
      _ when item.type == 'workout' => 'Workout',
      _ when item.isPrs => 'PRs',
      _ => null,
    };
    return GroupableTile(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: _opens(item) ? () => openImport(context, ref, item) : null,
              borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
              child: Row(
                children: [
                  SizedBox(width: 40, child: ImportLeading(item: item, size: 32)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.shortName,
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (detail != null) Text(detail, style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: _wideColumns.status,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ImportStatusText(item: item, maxLines: 1),
                        if (item.state == ImportItemState.uploading) ...[
                          const SizedBox(height: 4),
                          _UploadBar(item: item),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: _wideColumns.started,
                    child: Text(importStartedLabel(item.startedAt, DateTime.now()), style: muted),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: _wideColumns.action,
            child: Align(alignment: Alignment.centerRight, child: _RowAction(item: item)),
          ),
        ],
      ),
    );
  }
}
