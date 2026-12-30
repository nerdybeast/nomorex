import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Wheels side by side, such as hour, minute and AM/PM, with one band across
/// all of them marking the chosen row. [children] are [WheelColumn]s and
/// anything fixed between them (a colon).
class WheelPicker extends StatelessWidget {
  const WheelPicker({super.key, required this.children});

  final List<Widget> children;

  /// How tall one row is: a full touch target, and taller with larger text.
  static double rowHeightOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(30).clamp(NomorexSizes.controlHeightLg, 72).toDouble();

  @override
  Widget build(BuildContext context) {
    final p = NomorexTokens.of(context).palette;
    final row = rowHeightOf(context);
    return SizedBox(
      height: row * 4,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            height: row,
            decoration: BoxDecoration(color: p.bg3, borderRadius: BorderRadius.circular(NomorexSizes.radiusMd)),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: children),
        ],
      ),
    );
  }
}

/// One wheel of a [WheelPicker]. Drag or flick it, tap a row, scroll over it
/// with a mouse, or focus it and press the up and down arrows. Screen readers
/// get one adjustable control named [label].
class WheelColumn extends StatefulWidget {
  const WheelColumn({
    super.key,
    required this.label,
    required this.items,
    required this.initialIndex,
    required this.onChanged,
    this.loops = false,
  });

  final String label;
  final List<String> items;
  final int initialIndex;

  /// Called with the index in [items] as each row reaches the middle.
  final ValueChanged<int> onChanged;

  /// Goes round, so 12 is followed by 1.
  final bool loops;

  @override
  State<WheelColumn> createState() => _WheelColumnState();
}

class _WheelColumnState extends State<WheelColumn> {
  late final _controller = FixedExtentScrollController(initialItem: widget.initialIndex);
  late int _selected = widget.initialIndex;
  bool _focused = false;

  /// Where a tap or key press is taking the wheel, so quick presses add up.
  int? _target;

  /// Mouse and trackpad scrolling not yet worth a row.
  double _scrolled = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _move(int by) async {
    var to = (_target ?? _controller.selectedItem) + by;
    if (!widget.loops) to = to.clamp(0, widget.items.length - 1);
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToItem(to);
      return;
    }
    _target = to;
    await _controller.animateToItem(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic);
    if (_target == to) _target = null;
  }

  void _changed(int index) {
    setState(() => _selected = index);
    HapticFeedback.selectionClick();
    widget.onChanged(index);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      _ => 0,
    };
    if (by == 0) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) _move(by);
    return KeyEventResult.handled;
  }

  // Left to the wheel itself, a trackpad's small scrolls each snap back to the
  // row they started on, and a mouse's big ones skip rows.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      _scrolled += (event as PointerScrollEvent).scrollDelta.dy;
      if (_scrolled.abs() < WheelPicker.rowHeightOf(context)) return;
      _move(_scrolled.sign.toInt());
      _scrolled = 0;
    });
  }

  String? _itemAt(int index) {
    if (widget.loops) return widget.items[index % widget.items.length];
    return index < 0 || index >= widget.items.length ? null : widget.items[index];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final row = WheelPicker.rowHeightOf(context);
    final next = _itemAt(_selected + 1);
    final previous = _itemAt(_selected - 1);
    final rows = [
      for (final (i, item) in widget.items.indexed)
        Center(
          child: Text(
            item,
            maxLines: 1,
            softWrap: false,
            style: tokens.stepperValue.copyWith(color: i == _selected ? p.fg1 : p.fg3),
          ),
        ),
    ];

    return Flexible(
      child: Semantics(
        container: true,
        slider: true,
        label: widget.label,
        value: widget.items[_selected],
        increasedValue: next,
        decreasedValue: previous,
        onIncrease: next == null ? null : () => _move(1),
        onDecrease: previous == null ? null : () => _move(-1),
        child: Focus(
          onKeyEvent: _onKey,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _move(((details.localPosition.dy - row * 2) / row).round()),
            child: SizedBox(
              width: MediaQuery.textScalerOf(context).scale(72),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ExcludeSemantics(
                    child: ScrollConfiguration(
                      // A mouse drags it too.
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: PointerDeviceKind.values.toSet(),
                        scrollbars: false,
                      ),
                      child: ListWheelScrollView.useDelegate(
                        controller: _controller,
                        physics: const FixedExtentScrollPhysics(),
                        itemExtent: row,
                        diameterRatio: 1.6,
                        onSelectedItemChanged: _changed,
                        childDelegate: widget.loops
                            ? ListWheelChildLoopingListDelegate(children: rows)
                            : ListWheelChildListDelegate(children: rows),
                      ),
                    ),
                  ),
                  if (_focused)
                    IgnorePointer(
                      child: Container(
                        height: row,
                        decoration: BoxDecoration(
                          border: Border.all(color: p.primaryBorder, width: 2),
                          borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
                        ),
                      ),
                    ),
                  // On top, so it hears a scroll before the wheel does;
                  // everything else passes through.
                  Positioned.fill(
                    child: Listener(behavior: HitTestBehavior.translucent, onPointerSignal: _onPointerSignal),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
