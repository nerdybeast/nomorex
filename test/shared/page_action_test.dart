import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/shared/widgets/page_action.dart';

Future<void> _pump(WidgetTester tester, Size size, {String? hint}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PageAction(
            buttonKey: const Key('action'),
            hintKey: const Key('hint'),
            icon: Icons.play_arrow,
            label: 'Start program',
            hint: hint,
            onPressed: () {},
          ),
        ],
      ),
    ),
  ));
}

void main() {
  testWidgets('on a phone the button is full width with its hint underneath', (tester) async {
    await _pump(tester, const Size(390, 800), hint: 'Schedules 36 workouts from the date you pick.');
    final button = tester.getRect(find.byKey(const Key('action')));
    final hint = tester.getRect(find.byKey(const Key('hint')));
    expect(button.width, 390 - 32);
    expect(hint.top, greaterThan(button.bottom));
  });

  testWidgets('from 600px the button fits its label, left-aligned, hint beside it', (tester) async {
    await _pump(tester, const Size(1000, 800), hint: 'Schedules 36 workouts from the date you pick.');
    final button = tester.getRect(find.byKey(const Key('action')));
    final hint = tester.getRect(find.byKey(const Key('hint')));
    expect(button.left, 16);
    expect(button.width, lessThan(400)); // the column is 968px
    expect(hint.left, greaterThan(button.right));
    expect(hint.center.dy, closeTo(button.center.dy, 1));
  });

  testWidgets('from 600px a button with no hint still fits its label', (tester) async {
    await _pump(tester, const Size(1000, 800));
    final button = tester.getRect(find.byKey(const Key('action')));
    expect(button.left, 16);
    expect(button.width, lessThan(400)); // the column is 968px
  });

  testWidgets('a trailing link sits beside the button from 600px, under it on a phone', (tester) async {
    Future<void> pumpTrailing(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PageAction(
            buttonKey: const Key('action'),
            label: 'Do this workout again',
            onPressed: () {},
            trailing: TextButton(key: const Key('link'), onPressed: () {}, child: const Text('View history')),
          ),
        ),
      ));
    }

    addTearDown(tester.view.reset);
    await pumpTrailing(const Size(1000, 800));
    var button = tester.getRect(find.byKey(const Key('action')));
    var link = tester.getRect(find.byKey(const Key('link')));
    expect(link.left, greaterThan(button.right));
    expect(link.center.dy, closeTo(button.center.dy, 1));

    await pumpTrailing(const Size(390, 800));
    button = tester.getRect(find.byKey(const Key('action')));
    link = tester.getRect(find.byKey(const Key('link')));
    expect(button.width, 390);
    expect(link.top, greaterThanOrEqualTo(button.bottom));
    expect(link.right, 390);
  });

  testWidgets('busy shows a spinner, keeps the label and disables the button', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PageAction(label: 'Do this workout again', busy: true, onPressed: () => taps++),
      ),
    ));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Do this workout again'), findsOneWidget);
    await tester.tap(find.text('Do this workout again'));
    expect(taps, 0);
  });
}
