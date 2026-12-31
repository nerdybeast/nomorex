import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/duration_formatter.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/wheel_picker.dart';
import '../utils/session_times.dart';

enum SessionTimeField { start, finish }

/// Changes a workout's start or finish time (#254): its date, and its time on
/// hour, minute and AM/PM wheels. The button says what the total becomes. A
/// bottom sheet on a phone, a panel wider. Returns the new time, or null when
/// it was dismissed or left as it was.
///
/// The start stays before the finish, and the finish can't be later than
/// [now]. A time outside that can be reached, since the way from one time to
/// another may pass through it (11 PM on the way to 11 AM), but not saved.
Future<DateTime?> showSessionTimeSheet(
  BuildContext context, {
  required SessionTimes times,
  required SessionTimeField field,
  required DateTime now,
}) => showTimeSheet(context, _SessionTimeBody(times: times, field: field, now: now));

/// A bottom sheet on a phone, a panel wider: how every sheet with time wheels
/// opens.
Future<T?> showTimeSheet<T>(BuildContext context, Widget body) => isMobile(context)
      ? showModalBottomSheet<T>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (ctx) => Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: body,
          ),
        )
      : showDialog<T>(
          context: context,
          builder: (ctx) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(padding: const EdgeInsets.only(top: 20), child: body),
            ),
          ),
        );

/// Hour, minute and AM/PM wheels showing [at]'s time of day, for a
/// [WheelPicker]. [at] is read as each wheel turns, so two turning at once
/// both count. [onChanged] gets the new hour (0–23) and minute.
List<Widget> clockWheels(BuildContext context, DateTime Function() at, void Function(int hour, int minute) onChanged) => [
  WheelColumn(
    key: const Key('session_time_hour'),
    label: 'Hour',
    items: [for (var h = 0; h < 12; h++) '${h == 0 ? 12 : h}'],
    initialIndex: at().hour % 12,
    loops: true,
    onChanged: (i) => onChanged(at().hour ~/ 12 * 12 + i, at().minute),
  ),
  ExcludeSemantics(child: Text(':', style: NomorexTokens.of(context).stepperValue)),
  WheelColumn(
    key: const Key('session_time_minute'),
    label: 'Minute',
    items: [for (var m = 0; m < 60; m++) '$m'.padLeft(2, '0')],
    initialIndex: at().minute,
    loops: true,
    onChanged: (i) => onChanged(at().hour, i),
  ),
  WheelColumn(
    key: const Key('session_time_period'),
    label: 'AM or PM',
    items: const ['AM', 'PM'],
    initialIndex: at().hour ~/ 12,
    onChanged: (i) => onChanged(at().hour % 12 + i * 12, at().minute),
  ),
];

class _SessionTimeBody extends StatefulWidget {
  const _SessionTimeBody({required this.times, required this.field, required this.now});

  final SessionTimes times;
  final SessionTimeField field;
  final DateTime now;

  @override
  State<_SessionTimeBody> createState() => _SessionTimeBodyState();
}

class _SessionTimeBodyState extends State<_SessionTimeBody> {
  late final bool _isStart = widget.field == SessionTimeField.start;
  late final DateTime _start = toMinute(widget.times.startedAt.toLocal());
  late final DateTime _finish = toMinute(widget.times.finishedAt.toLocal());
  late final DateTime _initial = _isStart ? _start : _finish;
  late DateTime _at = _initial;

  // The limits never leave out the time it already has, so a workout under a
  // minute long still opens as it is.
  late final DateTime _min = _isStart ? DateTime(2000) : _earlier(_start.add(const Duration(minutes: 1)), _initial);
  late final DateTime _max = _later(
    _isStart ? _finish.subtract(const Duration(minutes: 1)) : toMinute(widget.now.toLocal()),
    _initial,
  );

  static DateTime _earlier(DateTime a, DateTime b) => a.isBefore(b) ? a : b;
  static DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  void _setTime({required int hour, required int minute}) =>
      setState(() => _at = DateTime(_at.year, _at.month, _at.day, hour, minute));

  Future<void> _pickDate() async {
    final picked = await showDatePicker(context: context, initialDate: _at, firstDate: _min, lastDate: _max);
    if (picked == null || !mounted) return;
    setState(() => _at = DateTime(picked.year, picked.month, picked.day, _at.hour, _at.minute));
  }

  /// [t], with its date when that isn't the day being edited.
  String _limit(DateTime t) =>
      DateUtils.isSameDay(t, _at) ? formatTime(t) : '${formatShortDate(t)}, ${formatTime(t)}';

  /// Why the time can't be saved, or null when it can.
  String? get _problem {
    if (_at.isAfter(_max)) {
      return _isStart ? 'It has to be before the finish, ${_limit(_finish)}' : "It can't be later than now";
    }
    if (_at.isBefore(_min)) {
      return 'It has to be after the start, ${_limit(_start)}. To go earlier, change the start first.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final problem = _problem;
    final times = _isStart ? widget.times.copyWith(startedAt: _at) : widget.times.copyWith(finishedAt: _at);

    return SingleChildScrollView(
      key: const Key('session_time_sheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_isStart ? 'Start time' : 'Finish time', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(_isStart ? 'When you started training' : 'When you finished your last set', style: tokens.bodySmall),
          const SizedBox(height: 20),
          MergeSemantics(
            child: Semantics(
              button: true,
              child: InkWell(
                key: const Key('session_time_date'),
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    suffixIcon: Icon(Icons.calendar_today_outlined, size: 20),
                  ),
                  child: Text(formatDate(_at)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          WheelPicker(
            key: const Key('session_time_wheels'),
            children: [
              ...clockWheels(context, () => _at, (hour, minute) => _setTime(hour: hour, minute: minute)),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: problem != null,
            child: Text(
              problem ??
                  (_isStart ? 'Before the finish, ${_limit(_finish)}' : 'After the start, ${_limit(_start)}'),
              key: const Key('session_time_hint'),
              textAlign: TextAlign.center,
              style: problem == null ? tokens.bodySmall : tokens.bodySmall.copyWith(color: theme.colorScheme.error),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('session_time_save'),
            // Left alone, the recorded time keeps its seconds.
            onPressed: problem != null
                ? null
                : () => Navigator.pop(context, _at.isAtSameMomentAs(_initial) ? null : _at),
            child: Text(problem != null ? 'Save' : 'Save · ${formatHoursMinutes(times.total)} total'),
          ),
        ],
      ),
    );
  }
}
