import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/list_group.dart';
import '../models/import_list_item.dart';
import '../providers/ai_import_jobs_provider.dart';
import '../providers/ai_import_runs_provider.dart';

/// The square at the start of an import's row: a spinner while it runs,
/// then a mark for where it ended up.
class ImportStatusTile extends StatelessWidget {
  const ImportStatusTile({super.key, required this.state, this.size = 32});

  final ImportItemState state;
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
      ImportItemState.ready => Icon(Icons.checklist, size: iconSize, color: fg),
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

/// Minutes and seconds since [since], ticking: "1:12".
class ImportElapsed extends StatefulWidget {
  const ImportElapsed({super.key, required this.since, this.style});

  final DateTime since;
  final TextStyle? style;

  @override
  State<ImportElapsed> createState() => _ImportElapsedState();
}

class _ImportElapsedState extends State<ImportElapsed> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().difference(widget.since);
    final seconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
    return Semantics(
      label: 'Running for $seconds seconds',
      excludeSemantics: true,
      child: Text(
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
        style: (widget.style ?? Theme.of(context).textTheme.bodySmall)?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// When an import started, for the list: "Today 9:41", "Nov 27".
String importStartedLabel(DateTime startedAt, DateTime now) {
  final local = startedAt.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  if (!local.isBefore(today)) return 'Today ${DateFormat.jm().format(local)}';
  if (local.year == now.year) return DateFormat.MMMd().format(local);
  return DateFormat.yMMMd().format(local);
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
    case ImportItemState.saved when item.savedProgramId != null:
      context.push(AppConstants.routeProgramDetail(item.savedProgramId!));
    case ImportItemState.saved when item.savedWorkoutId != null:
      context.push(AppConstants.routeWorkoutDetail(item.savedWorkoutId!));
    case final state when state.didntFinish:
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
              Text(failure?.title ?? item.statusLabel, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(item.name, style: theme.textTheme.bodySmall?.copyWith(color: tokens.palette.fg3)),
              const SizedBox(height: 12),
              Text(
                failure?.message ??
                    item.failureMessage ??
                    (item.state == ImportItemState.cancelled ? 'You stopped this import.' : ''),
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
              if (item.canTryAgain) ...[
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
/// the tappable part, so it's its own semantics node.
class _RowAction extends ConsumerWidget {
  const _RowAction({required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final key = Key('ai_import_row_action_${item.importId}');
    return switch (item.state) {
      _ when item.canCancel => TextButton(
        key: key,
        onPressed: () => cancelImport(context, ref, item),
        child: const Text('Cancel'),
      ),
      ImportItemState.ready => FilledButton(
        key: key,
        // The theme's buttons fill their width; in a row this one fits its label.
        style: tokens.secondaryButtonStyle.copyWith(
          minimumSize: const WidgetStatePropertyAll(Size(64, 36)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
        ),
        onPressed: () => openImport(context, ref, item),
        child: const Text('Review'),
      ),
      ImportItemState.saved when item.savedProgramId != null || item.savedWorkoutId != null => TextButton(
        key: key,
        onPressed: () => openImport(context, ref, item),
        child: const Text('Open'),
      ),
      final state when state.didntFinish && item.canTryAgain => TextButton(
        key: key,
        onPressed: () => tryImportAgain(context, ref, item),
        child: const Text('Try again'),
      ),
      final state when state.didntFinish => TextButton(
        key: key,
        onPressed: () => showImportDetails(context, ref, item),
        child: const Text('Details'),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

/// The status line and, while it runs, its progress.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: importStatusColor(context, item.state),
      fontWeight: item.state == ImportItemState.ready ? FontWeight.w500 : null,
    );
    return Text(
      item.state == ImportItemState.failed && item.failureMessage != null
          ? '${item.statusLabel}: ${item.failureMessage}'
          : item.statusLabel,
      key: Key('ai_import_row_status_${item.importId}'),
      style: style,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    final reading = item.state == ImportItemState.reading;
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: reading ? null : item.uploadProgress,
              minHeight: 4,
              color: reading ? palette.primary : palette.fg2,
              backgroundColor: palette.bg3,
            ),
          ),
        ),
        const SizedBox(width: 8),
        ImportElapsed(since: item.run?.startedAt ?? item.startedAt),
      ],
    );
  }
}

/// One import on a phone: status, name and status line, progress while it
/// runs, and its action beside it.
class ImportRow extends ConsumerWidget {
  const ImportRow({super.key, required this.item});

  final ImportListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final opens = item.state == ImportItemState.ready || item.state == ImportItemState.saved || item.state.didntFinish;
    return GroupableTile(
      key: Key('ai_import_row_${item.importId}'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: opens ? () => openImport(context, ref, item) : null,
              borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
              child: Row(
                children: [
                  ImportStatusTile(state: item.state),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          item.name,
                          style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        _StatusLine(item: item),
                        if (item.state.isRunning) ...[const SizedBox(height: 6), _Progress(item: item)],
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
const _wideColumns = (status: 200.0, readBy: 140.0, started: 110.0, action: 112.0);

/// The desktop table: import, status, who read it, when it started.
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            head('Import'),
            head('Status', width: _wideColumns.status),
            head('Read by', width: _wideColumns.readBy),
            head('Started', width: _wideColumns.started),
            const SizedBox(width: 112),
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
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final opens = item.state == ImportItemState.ready || item.state == ImportItemState.saved || item.state.didntFinish;
    final detail = switch (item) {
      _ when item.state == ImportItemState.failed || item.state == ImportItemState.stopped => item.failureMessage,
      _ when item.type == 'program' => 'Program',
      _ when item.type == 'workout' => 'Workout',
      _ => switch (item.job?.source?.label ?? item.run?.source.label) {
        final label? when label != item.name => label,
        _ => null,
      },
    };
    return GroupableTile(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: opens ? () => openImport(context, ref, item) : null,
              borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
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
                    child: Row(
                      children: [
                        ImportStatusTile(state: item.state, size: 24),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                item.statusLabel,
                                key: Key('ai_import_row_status_${item.importId}'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: importStatusColor(context, item.state),
                                  fontWeight: item.state == ImportItemState.ready ? FontWeight.w500 : null,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (item.state.isRunning) ...[const SizedBox(height: 4), _Progress(item: item)],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(width: _wideColumns.readBy - 12, child: Text(item.readBy, style: muted)),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: _wideColumns.started - 12,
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
