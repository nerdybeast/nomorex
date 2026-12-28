import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/duration_formatter.dart';
import '../../../shared/widgets/number_stepper_field.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../utils/session_times.dart';

enum SessionTimeField { start, finish }

/// Changes a workout's start or finish time (#254): its date, and its time in
/// 5-minute steps or typed. The button says what the total becomes. A bottom
/// sheet on a phone, a panel wider. Returns the new time, or null when it was
/// dismissed or left as it was.
///
/// The start stays before the finish, and the finish can't be later than
/// [now].
Future<DateTime?> showSessionTimeSheet(
  BuildContext context, {
  required SessionTimes times,
  required SessionTimeField field,
  required DateTime now,
}) {
  final body = _SessionTimeBody(times: times, field: field, now: now);
  return isMobile(context)
      ? showModalBottomSheet<DateTime>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (ctx) => Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: body,
          ),
        )
      : showDialog<DateTime>(
          context: context,
          builder: (ctx) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(padding: const EdgeInsets.only(top: 20), child: body),
            ),
          ),
        );
}

const _step = 5;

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

  // The stepper counts minutes since the epoch, so stepping past midnight
  // moves the date with it.
  static double _toValue(DateTime t) => (t.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute).toDouble();
  static DateTime _fromValue(double v) =>
      DateTime.fromMillisecondsSinceEpoch(v.round() * Duration.millisecondsPerMinute);

  DateTime _onDay(DateTime day, int minutes) => DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60);

  double? _parse(String text) {
    final minutes = parseTimeOfDay(text, afternoon: _at.hour >= 12);
    return minutes == null ? null : _toValue(_onDay(_at, minutes));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(context: context, initialDate: _at, firstDate: _min, lastDate: _max);
    if (picked == null || !mounted) return;
    setState(() => _at = _earlier(_later(_onDay(picked, _at.hour * 60 + _at.minute), _min), _max));
  }

  String get _hint {
    if (_at.add(const Duration(minutes: _step)).isAfter(_max)) {
      return _isStart ? "It can't be after the finish, ${formatTime(_finish)}" : "It can't be later than now";
    }
    if (!_isStart && _at.subtract(const Duration(minutes: _step)).isBefore(_min)) {
      return 'It has to be after the start, ${formatTime(_start)}. To go earlier, change the start first.';
    }
    return 'Tap the time to type it';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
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
          NumberStepperField(
            key: const Key('session_time_stepper'),
            label: 'Time',
            value: _toValue(_at),
            min: _toValue(_min),
            max: _toValue(_max),
            step: _step.toDouble(),
            decimals: 0,
            onChanged: (v) => setState(() => _at = _fromValue(v)),
            formatValue: (v) => formatTime(_fromValue(v)),
            parseValue: _parse,
            keyboardType: TextInputType.datetime,
            widthSample: '12:00 PM',
            valueTextStyle: tokens.stepperValue,
            valueDecoration: tokens.stepperValueDecoration,
            decrementButtonStyle: tokens.stepperDecrementStyle,
            incrementButtonStyle: tokens.stepperIncrementStyle,
          ),
          const SizedBox(height: 4),
          Text(_hint, key: const Key('session_time_hint'), style: tokens.bodySmall),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('session_time_save'),
            // Left alone, the recorded time keeps its seconds.
            onPressed: () => Navigator.pop(context, _at.isAtSameMomentAs(_initial) ? null : _at),
            child: Text('Save · ${formatHoursMinutes(times.total)} total'),
          ),
        ],
      ),
    );
  }
}
