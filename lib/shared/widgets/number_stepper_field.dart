import 'package:material_ui/material_ui.dart';

/// A labeled numeric input with tap-to-adjust [-] / [+] buttons, floored at
/// [min]; the middle field also accepts direct typed entry.
///
/// Style params default to `null`, which falls back to ambient theme
/// defaults — existing callers get no visual change unless they opt in.
class NumberStepperField extends StatefulWidget {
  const NumberStepperField({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    this.max,
    required this.step,
    required this.decimals,
    required this.onChanged,
    this.decrementButtonStyle,
    this.incrementButtonStyle,
    this.valueTextStyle,
    this.valueDecoration,
    this.compact = false,
    this.labelAction,
    this.formatValue,
    this.parseValue,
    this.keyboardType,
    this.widthSample,
  });

  final String label;
  final double value;
  final double min;
  /// Optional ceiling: + is disabled at it and typed values are clamped.
  final double? max;
  final double step;
  final int decimals;
  final ValueChanged<double> onChanged;
  final ButtonStyle? decrementButtonStyle;
  final ButtonStyle? incrementButtonStyle;
  final TextStyle? valueTextStyle;
  final InputDecoration? valueDecoration;

  /// Just the [-] value [+] cluster, sized to its content, for a row that
  /// shows its own label (the "Add sets" sheet). [label] still names the
  /// buttons for assistive tech ("Increase Reps").
  final bool compact;

  /// A small control right after the label (e.g. a remove ✕ on an optional
  /// field), so the stepper itself stays on the same right edge as the
  /// fields around it. Ignored when [compact], which shows no label.
  final Widget? labelAction;

  /// How the value is written in the field, and read back from what's typed,
  /// for a value that isn't a plain number (a time, "1:30"). Defaults to the
  /// number at [decimals]. [parseValue] returns null for text that isn't a
  /// value yet, which is left alone while typing.
  final String Function(double value)? formatValue;
  final double? Function(String text)? parseValue;

  /// The keyboard for typing; a decimal number pad by default.
  final TextInputType? keyboardType;

  /// The widest value the field should always have room for ("00:00:00" for
  /// a time), so it doesn't change width as the value grows. Whatever it
  /// shows still fits when it's wider than this: the field is never
  /// narrower than its text, so "124.5" isn't cut to "124.!".
  final String? widthSample;

  @override
  State<NumberStepperField> createState() => _NumberStepperFieldState();
}

class _NumberStepperFieldState extends State<NumberStepperField> {
  late final _controller = TextEditingController(text: _format(widget.value));
  final _focusNode = FocusNode();

  // Caps precision at widget.decimals but drops a trailing ".0"/".50" etc
  // so a whole number reads as "205", not "205.0" — the decimal only shows
  // up once the value actually has a nonzero fractional part.
  String _format(double v) {
    if (widget.formatValue case final f?) return f(v);
    var text = v.toStringAsFixed(widget.decimals);
    if (!text.contains('.')) return text;
    text = text.replaceFirst(RegExp(r'0+$'), '');
    return text.endsWith('.') ? text.substring(0, text.length - 1) : text;
  }

  @override
  void initState() {
    super.initState();
    // Tabbing or clicking away doesn't fire onSubmitted (that only fires on
    // Enter/"done"), so a typed value would otherwise be silently dropped.
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) _commitTyped();
    });
  }

  @override
  void didUpdateWidget(NumberStepperField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A value we just reported from typing comes straight back here; leave
    // the text alone so "10." or a half-typed "1" isn't reformatted mid-edit.
    if (oldWidget.value != widget.value && widget.value != _typedValue) {
      _controller.text = _format(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// The last value reported while the user was typing, so
  /// [didUpdateWidget] can tell it apart from a change made elsewhere.
  double? _typedValue;

  double _clamp(double next) {
    final ceiling = widget.max;
    final clamped = next < widget.min
        ? widget.min
        : (ceiling != null && next > ceiling ? ceiling : next);
    return double.parse(clamped.toStringAsFixed(widget.decimals));
  }

  // Reports each keystroke that parses. The field can't rely on
  // submit/blur alone: iOS's number pad has no Done key, and tapping a
  // dialog's Save button neither submits nor unfocuses the field, so the
  // typed value would be lost (typing 100 saved 0).
  double? _parse(String text) => widget.parseValue != null ? widget.parseValue!(text) : double.tryParse(text);

  void _onTyped(String text) {
    final parsed = _parse(text);
    if (parsed == null) return;
    final next = _clamp(parsed);
    _typedValue = next;
    if (next != widget.value) widget.onChanged(next);
  }

  // On submit or blur, also tidy the text to the clamped, formatted value.
  void _commitTyped() {
    final next = _clamp(_parse(_controller.text) ?? widget.value);
    _typedValue = null;
    _controller.text = _format(next);
    widget.onChanged(next);
  }

  void _apply(double next) {
    _typedValue = null;
    widget.onChanged(_clamp(next));
  }

  /// The narrowest the value field gets: room for a few digits.
  static const _minCompactWidth = 52.0;
  static const _minWidth = 80.0;

  /// Room past the text for the cursor and a little air.
  static const _cursorRoom = 6.0;

  /// The field's width: its minimum, or the text it shows (or
  /// [NumberStepperField.widthSample]) measured in its own style, whichever
  /// is wider.
  double _fieldWidth(BuildContext context, InputDecoration decoration) {
    final style = Theme.of(context).textTheme.bodyLarge?.merge(widget.valueTextStyle) ?? widget.valueTextStyle;
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final padding = decoration.contentPadding?.resolve(TextDirection.ltr).horizontal ?? 24;
    final sample = widget.widthSample;
    final text = [measure(_controller.text), if (sample != null) measure(sample)].reduce((a, b) => a > b ? a : b);
    final min = widget.compact ? _minCompactWidth : _minWidth;
    final needed = (text + padding + _cursorRoom).ceilToDouble();
    return needed > min ? needed : min;
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final decoration = widget.valueDecoration ?? const InputDecoration();
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 0 : 4),
      child: Row(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (!compact)
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.label,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                  ?widget.labelAction,
                ],
              ),
            ),
          // Named for assistive tech (and for scripts/web-shot.mjs flows,
          // which find buttons by role + name): an icon alone has no label.
          // MergeSemantics folds the label into the button's own node rather
          // than a separate unlabelled-button-in-a-labelled-group.
          MergeSemantics(
            child: Semantics(
              label: 'Decrease ${widget.label}',
              child: IconButton(
                icon: const Icon(Icons.remove, size: 20),
                style: widget.decrementButtonStyle,
                onPressed: widget.value - widget.step < widget.min
                    ? null
                    : () => _apply(widget.value - widget.step),
              ),
            ),
          ),
          SizedBox(width: compact ? 4 : 8),
          // Rebuilt on every keystroke so the field widens as it's typed in.
          ValueListenableBuilder(
            valueListenable: _controller,
            builder: (context, _, child) => SizedBox(width: _fieldWidth(context, decoration), child: child),
            child: Semantics(
              label: compact ? widget.label : null,
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                textAlign: TextAlign.center,
                style: widget.valueTextStyle,
                decoration: decoration,
                keyboardType: widget.keyboardType ?? const TextInputType.numberWithOptions(decimal: true),
                onChanged: _onTyped,
                onSubmitted: (_) => _commitTyped(),
              ),
            ),
          ),
          SizedBox(width: compact ? 4 : 8),
          MergeSemantics(
            child: Semantics(
              label: 'Increase ${widget.label}',
              child: IconButton(
                icon: const Icon(Icons.add, size: 20),
                style: widget.incrementButtonStyle,
                onPressed: widget.max != null && widget.value + widget.step > widget.max!
                    ? null
                    : () => _apply(widget.value + widget.step),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
