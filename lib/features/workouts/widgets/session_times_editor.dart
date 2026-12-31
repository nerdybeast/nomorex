import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/duration_formatter.dart';
import '../utils/session_times.dart';
import 'session_time_sheet.dart';

/// The Finish screen's times (#254): the total, then when the workout started
/// and finished, each with a pencil. Always shown, so starting late,
/// forgetting to finish and adding a workout afterwards are all fixed the
/// same way. A total that looks wrong adds a reminder, which never stops the
/// save.
class SessionTimesEditor extends StatelessWidget {
  const SessionTimesEditor({
    super.key,
    required this.times,
    required this.lastLogged,
    required this.onChanged,
  });

  final SessionTimes times;

  /// When the last set was logged, offered as the finish of a workout that
  /// looks too long.
  final DateTime? lastLogged;

  /// Called with the one time that changed. Null while saving.
  final void Function({DateTime? startedAt, DateTime? finishedAt})? onChanged;

  Future<void> _edit(BuildContext context, SessionTimeField field) async {
    final picked = await showSessionTimeSheet(context, times: times, field: field, now: DateTime.now());
    if (picked == null) return;
    field == SessionTimeField.start ? onChanged?.call(startedAt: picked) : onChanged?.call(finishedAt: picked);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final total = formatHoursMinutes(times.total);
    final last = lastLogged;
    final offerLast = last != null && last.isAfter(times.startedAt) && last.isBefore(times.finishedAt);

    Widget cell(SessionTimeField field, String label, DateTime at) => TimeCell(
        key: Key('finish_time_${field.name}'),
        label: label,
        time: formatTime(at),
        date: times.spansDays ? formatShortDate(at.toLocal()) : null,
        action: 'Change ${field.name} time',
        onTap: onChanged == null ? null : () => _edit(context, field),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            Text(total, key: const Key('finish_total'), style: tokens.timer),
            if (times.paused > Duration.zero)
              Text('after ${formatHoursMinutes(times.paused)} paused', style: tokens.bodySmall),
          ],
        ),
        const SizedBox(height: 12),
        TimeCells(
          children: [
            cell(SessionTimeField.start, 'Started', times.startedAt),
            cell(SessionTimeField.finish, 'Finished', times.finishedAt),
          ],
        ),
        if (times.isLong)
          _TimeReminder(
            key: const Key('finish_long'),
            title: 'Did this really take $total?',
            body: 'If you forgot to tap Finish, change the finish time.',
            action: offerLast
                ? FilledButton(
                    key: const Key('finish_use_last_logged'),
                    style: tokens.secondaryButtonStyle.copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
                      // Room for a second line on a narrow phone.
                      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                    ),
                    onPressed: onChanged == null ? null : () => onChanged!(finishedAt: last),
                    child: Text('Use ${formatTime(last)}, your last logged set'),
                  )
                : null,
          )
        else if (times.isShort)
          _TimeReminder(
            key: const Key('finish_short'),
            title: times.total.inMinutes == 0 ? 'Less than a minute?' : 'Only $total?',
            body: "If you're adding a workout you already did, change the start and finish times to match.",
          ),
      ],
    );
  }
}

/// [TimeCell]s side by side in one bordered box.
class TimeCells extends StatelessWidget {
  const TimeCells({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = NomorexTokens.of(context).palette;
    // A Material so the cells' ink shows over the fill.
    return Material(
      color: p.bg1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: p.borderDefault),
        borderRadius: BorderRadius.circular(10),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, cell) in children.indexed) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: p.borderSubtle),
              Expanded(child: cell),
            ],
          ],
        ),
      ),
    );
  }
}

/// One time. The whole cell opens the sheet; the pencil only says it can.
class TimeCell extends StatelessWidget {
  const TimeCell({
    super.key,
    required this.label,
    required this.time,
    this.date,
    required this.action,
    required this.onTap,
    this.showPencil = true,
  });

  final String label;
  final String time;

  /// Shown only when start and finish fall on different days.
  final String? date;
  final String action;
  final VoidCallback? onTap;

  /// Off where three cells leave no room for it on a phone.
  final bool showPencil;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = NomorexTokens.of(context).palette;
    final small = theme.textTheme.bodySmall?.copyWith(color: p.fg3);
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: showPencil ? null : action,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: small),
                      Text(
                        time,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: p.fg1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (date case final date?) Text(date, style: small),
                    ],
                  ),
                ),
                if (showPencil) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.edit_outlined, size: 16, color: p.fg2, semanticLabel: action),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An orange reminder to check the times, in the look of the summary's "needs
/// a weight" card.
class _TimeReminder extends StatelessWidget {
  const _TimeReminder({super.key, required this.title, required this.body, this.action});

  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.primarySubtle,
          border: Border.all(color: p.primaryBorder),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 22, color: p.primaryText),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(body, style: tokens.bodySmall.copyWith(color: p.fg1)),
                    if (action case final action?) ...[const SizedBox(height: 12), action],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
