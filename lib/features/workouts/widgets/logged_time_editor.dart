import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/duration_formatter.dart';
import '../../../shared/widgets/action_sheet.dart';
import '../../../shared/widgets/wheel_picker.dart';
import '../utils/logged_time.dart';
import 'session_time_sheet.dart';
import 'session_times_editor.dart';

/// "Today", "Yesterday", "Dec 20", or with its year when that's another one.
String loggedDayLabel(DateTime day, DateTime now) => switch (daysAgo(day, now)) {
  0 => 'Today',
  1 => 'Yesterday',
  _ => day.year == now.year ? formatShortDate(day) : formatDate(day),
};

/// When a workout logged afterwards was done (#268): its day, start time and
/// length, each opening its own sheet, over a line saying when that finished.
class LoggedTimeEditor extends StatelessWidget {
  const LoggedTimeEditor({super.key, required this.time, required this.hasHistory, required this.onChanged});

  final LoggedTime time;

  /// The length shown first came from the lifter's own workouts.
  final bool hasHistory;

  /// Null while saving.
  final ValueChanged<LoggedTime>? onChanged;

  Future<void> _pickDay(BuildContext context) async {
    final now = DateTime.now();
    final latest = time.latestDay(now);
    final picked = await showActionSheet<int>(
      context,
      title: 'When did you do it?',
      actions: [
        // Not offered when a workout this long can't have started today yet.
        if (daysAgo(latest, now) == 0) const SheetAction(0, 'Today', Icons.today_outlined),
        const SheetAction(1, 'Yesterday', Icons.history),
        const SheetAction(2, 'Pick another date', Icons.calendar_month_outlined),
      ],
    );
    if (picked == null || !context.mounted) return;
    final day = picked < 2
        ? DateTime(now.year, now.month, now.day - picked)
        : await showDatePicker(
            context: context,
            initialDate: time.startedAt.isAfter(latest) ? latest : time.startedAt,
            firstDate: DateTime(2000),
            lastDate: latest,
          );
    if (day != null) onChanged?.call(time.withDay(day, now));
  }

  Future<void> _pickWheels(BuildContext context, {required bool start}) async {
    final picked = await showTimeSheet<LoggedTime>(
      context,
      _LoggedTimeSheet(time: time, start: start, now: DateTime.now()),
    );
    if (picked != null) onChanged?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final enabled = onChanged != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TimeCells(
          children: [
            TimeCell(
              key: const Key('logged_date'),
              label: 'Date',
              time: loggedDayLabel(time.startedAt, DateTime.now()),
              action: 'Change the date',
              showPencil: false,
              onTap: enabled ? () => _pickDay(context) : null,
            ),
            TimeCell(
              key: const Key('logged_start'),
              label: 'Started',
              time: formatTime(time.startedAt),
              action: 'Change the start time',
              showPencil: false,
              onTap: enabled ? () => _pickWheels(context, start: true) : null,
            ),
            TimeCell(
              key: const Key('logged_duration'),
              label: 'Duration',
              time: formatHoursMinutes(time.duration),
              action: 'Change the duration',
              showPencil: false,
              onTap: enabled ? () => _pickWheels(context, start: false) : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          time.touched
              ? _finishedText(time)
              : hasHistory
              ? "Finished just now, and as long as you usually train. Change it if that's off."
              : "Finished just now, after an hour. Change it if that's off.",
          key: const Key('logged_time_note'),
          style: tokens.bodySmall,
        ),
      ],
    );
  }
}

/// "Finished at 6:40 PM", with the date when it ran past midnight.
String _finishedText(LoggedTime t) => DateUtils.isSameDay(t.startedAt, t.finishedAt)
    ? 'Finished at ${formatTime(t.finishedAt)}'
    : 'Finished ${formatShortDate(t.finishedAt)} at ${formatTime(t.finishedAt)}';

/// The start time or the length, on wheels. A time that would finish later
/// than now can be reached (the way to another may pass through it) but not
/// saved. Returns the changed time, or null when dismissed.
class _LoggedTimeSheet extends StatefulWidget {
  const _LoggedTimeSheet({required this.time, required this.start, required this.now});

  final LoggedTime time;
  final bool start;
  final DateTime now;

  @override
  State<_LoggedTimeSheet> createState() => _LoggedTimeSheetState();
}

class _LoggedTimeSheetState extends State<_LoggedTimeSheet> {
  late LoggedTime _time = widget.time;

  void _setLength(int hours, int minutes) =>
      setState(() => _time = widget.time.withDuration(Duration(hours: hours, minutes: minutes)));

  String? get _problem {
    if (_time.duration < const Duration(minutes: 1)) return 'It has to be at least a minute';
    if (!_time.isLate(widget.now)) return null;
    final at = _time.finishedAt;
    final when = DateUtils.isSameDay(at, widget.now) ? formatTime(at) : '${formatTime(at)} on ${formatShortDate(at)}';
    return 'That would finish at $when, later than now';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final problem = _problem;
    final hours = _time.duration.inHours;
    final minutes = _time.duration.inMinutes % 60;
    Widget unit(String text) => ExcludeSemantics(child: Text(text, style: theme.textTheme.titleMedium));

    return SingleChildScrollView(
      key: const Key('logged_time_sheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.start ? 'Start time' : 'Duration', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(widget.start ? 'When you started training' : 'How long you trained', style: tokens.bodySmall),
          const SizedBox(height: 20),
          WheelPicker(
            children: widget.start
                ? clockWheels(
                    context,
                    () => _time.startedAt,
                    (hour, minute) => setState(() => _time = _time.withTimeOfDay(hour, minute)),
                  )
                : [
                    WheelColumn(
                      key: const Key('logged_duration_hours'),
                      label: 'Hours',
                      items: [for (var h = 0; h < 24; h++) '$h'],
                      initialIndex: hours,
                      onChanged: (h) => _setLength(h, _time.duration.inMinutes % 60),
                    ),
                    unit('h'),
                    WheelColumn(
                      key: const Key('logged_duration_minutes'),
                      label: 'Minutes',
                      items: [for (var m = 0; m < 60; m++) '$m'],
                      initialIndex: minutes,
                      loops: true,
                      onChanged: (m) => _setLength(_time.duration.inHours, m),
                    ),
                    unit('min'),
                  ],
          ),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: problem != null,
            child: Text(
              problem ?? _finishedText(_time),
              key: const Key('logged_time_hint'),
              textAlign: TextAlign.center,
              style: problem == null ? tokens.bodySmall : tokens.bodySmall.copyWith(color: theme.colorScheme.error),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: tokens.secondaryButtonStyle,
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  key: const Key('logged_time_done'),
                  onPressed: problem != null
                      ? null
                      : () => Navigator.pop(context, identical(_time, widget.time) ? null : _time),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
