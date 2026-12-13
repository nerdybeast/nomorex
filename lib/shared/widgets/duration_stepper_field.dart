import 'package:material_ui/material_ui.dart';

import '../../core/utils/set_time_format.dart';
import 'number_stepper_field.dart';

/// A time in seconds as a [NumberStepperField]: shown and typed as a clock
/// ("1:30", "1:02:00"; plain "90" reads as 90 seconds), with [-] / [+]
/// stepping by [step] seconds. Its buttons are named like any stepper's
/// ("Decrease Time" / "Increase Time").
class DurationStepperField extends StatelessWidget {
  const DurationStepperField({
    super.key,
    required this.label,
    required this.seconds,
    required this.onChanged,
    this.min = 1,
    this.max = 86400,
    this.step = 15,
    this.compact = false,
    this.labelAction,
    this.valueTextStyle,
    this.valueDecoration,
  });

  final String label;
  final double seconds;
  final ValueChanged<double> onChanged;

  /// Bounds in seconds; the database allows 1 s to 24 h.
  final double min;
  final double max;
  final double step;
  final bool compact;
  final Widget? labelAction;
  final TextStyle? valueTextStyle;
  final InputDecoration? valueDecoration;

  @override
  Widget build(BuildContext context) => NumberStepperField(
        label: label,
        value: seconds,
        min: min,
        max: max,
        step: step,
        // A tenth of a second at most, as [formatSetTime] shows it.
        decimals: 1,
        onChanged: onChanged,
        compact: compact,
        labelAction: labelAction,
        valueTextStyle: valueTextStyle,
        valueDecoration: valueDecoration,
        formatValue: formatSetTime,
        parseValue: parseSetTime,
        // The colon isn't on every number pad.
        keyboardType: TextInputType.datetime,
        widthSample: kSetTimeWidthSample,
      );
}
