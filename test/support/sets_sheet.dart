import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Taps an editor's "Add sets" button and, with [load], picks that load in
/// the sheet: `weight`, `percentage`, `open` or `none` (the
/// `set_editor_load_<load>` segments). Without one, the sheet keeps the load
/// it opened on.
Future<void> openSetsSheet(WidgetTester tester, {String? load}) async {
  final button = find.text('Add sets');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  if (load != null) await chooseLoad(tester, load);
}

/// Picks [load] in an open sets sheet.
Future<void> chooseLoad(WidgetTester tester, String load) async {
  final segment = find.byKey(Key('set_editor_load_$load'));
  await tester.ensureVisible(segment);
  await tester.pumpAndSettle();
  await tester.tap(segment);
  await tester.pumpAndSettle();
}
