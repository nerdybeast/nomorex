import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:nomorex/features/ai/models/ai_import_limits.dart';
import 'package:nomorex/features/ai/providers/ai_import_gate_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_history_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_intake_provider.dart';
import 'package:nomorex/features/ai/screens/ai_import_screen.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/utils/import_file_check.dart';
import 'package:nomorex/features/ai/utils/import_file_picker.dart';
import 'package:nomorex/features/auth/providers/auth_provider.dart';

import '../support/call_counter.dart';

import 'ai_import_job_fakes.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/ai_fakes.dart';

const _limits = AiImportLimits(maxImages: 8, maxPdfPages: 10, maxImageBytes: 7000000, maxPdfBytes: 20000000);

final _pngBytes = img.encodePng(img.Image(width: 4, height: 4));
ImportPage _image() => ImportPage(type: ImportFileType.png, bytes: _pngBytes);
ImportPage _pdf({String? name, int? pages, int? textChars}) => ImportPage(
  type: ImportFileType.pdf,
  bytes: Uint8List.fromList('%PDF-1.7'.codeUnits),
  name: name,
  pdfPages: pages,
  pdfTextChars: textChars,
);

class _FakePicker implements ImportFilePicker {
  _FakePicker({this.canTakePhoto = false});

  @override
  final bool canTakePhoto;

  @override
  Future<XFile?> takePhoto() async => null;

  @override
  Future<List<XFile>> pickImages({required int limit}) async => const [];

  @override
  Future<List<XFile>> pickPdfs() async => const [];
}

class _StubHistory extends AiImportHistoryNotifier {
  @override
  Future<ImportHistory> build() async => const ImportHistory(jobs: [], hasMore: false, showDiscarded: false);
}

class _StubIntake extends AiImportIntakeNotifier {
  _StubIntake(this.initial);

  final ImportIntakeState initial;
  final submits = CallCounter();

  @override
  ImportIntakeState build() => initial;

  @override
  Future<void> submit({String? requestedType}) async => submits();
}

Future<_StubIntake> _pump(
  WidgetTester tester,
  ImportIntakeState initial, {
  bool canTakePhoto = false,
  Map<CloudAiProvider, String>? keys,
}) async {
  final intake = _StubIntake(initial);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentAuthUserProvider.overrideWithValue(null),
        aiImportLimitsProvider.overrideWith((ref) async => _limits),
        ...aiDeviceOverrides(keys: keys == null ? null : FakeAiKeyStore(keys: keys)),
        importFilePickerProvider.overrideWithValue(_FakePicker(canTakePhoto: canTakePhoto)),
        aiImportIntakeProvider.overrideWith(() => intake),
        aiImportHistoryProvider.overrideWith(_StubHistory.new),
        importListProvider.overrideWithValue(const AsyncData([])),
        aiImportGateProvider.overrideWith(() => FakeGate(const AiImportCheck(allowed: true))),
      ],
      child: const MaterialApp(home: AiImportScreen()),
    ),
  );
  // Not pumpAndSettle: an indeterminate progress bar never settles.
  await tester.pump();
  await tester.pump();
  return intake;
}

bool _enabled(WidgetTester tester, String key) => tester.widget<ButtonStyleButton>(find.byKey(Key(key))).enabled;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('states the limits and offers photos and PDFs', (tester) async {
    await _pump(tester, const ImportIntakeState());

    expect(find.textContaining('Up to 8 photos, or PDFs with up to 10 pages in all, each up to 20 MB.'), findsOneWidget);
    expect(find.text('PDFs'), findsOneWidget);
    expect(find.byKey(const Key('ai_import_take_photo')), findsNothing);
    expect(_enabled(tester, 'ai_import_choose_images'), isTrue);
    expect(_enabled(tester, 'ai_import_choose_pdf'), isTrue);
    expect(find.byKey(const Key('ai_import_upload')), findsNothing, reason: 'nothing to import yet');
  });

  testWidgets('offers the camera only where the picker can use one', (tester) async {
    await _pump(tester, const ImportIntakeState(), canTakePhoto: true);
    expect(find.byKey(const Key('ai_import_take_photo')), findsOneWidget);
  });

  testWidgets('lists chosen images with a working remove button each', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_image(), _image()]));

    expect(find.text('Page 1'), findsOneWidget);
    expect(find.text('Page 2'), findsOneWidget);
    expect(find.text('2/8'), findsOneWidget);
    expect(find.text('Add photos'), findsOneWidget, reason: 'never a PDF with images');
    expect(find.text('Import 2 photos'), findsOneWidget);
    expect(_enabled(tester, 'ai_import_upload'), isTrue);

    await tester.tap(find.byTooltip('Remove page 1'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2'), findsNothing);
    expect(find.text('1/8'), findsOneWidget);
  });

  testWidgets('chosen PDFs can have more PDFs added', (tester) async {
    await _pump(
      tester,
      ImportIntakeState(pages: [_pdf(name: 'week 1.pdf', pages: 2), _pdf(name: 'week 2.pdf', pages: 1)]),
      canTakePhoto: true,
    );

    expect(find.text('week 1.pdf'), findsOneWidget);
    expect(find.text('week 2.pdf'), findsOneWidget);
    expect(find.textContaining('2 pages'), findsOneWidget);
    expect(find.text('3/10 PAGES'), findsOneWidget);
    expect(find.text('Add PDFs'), findsOneWidget);
    expect(_enabled(tester, 'ai_import_add_more'), isTrue);
    expect(find.text('Import 2 PDFs'), findsOneWidget);
    expect(find.byTooltip('Remove week 1.pdf'), findsOneWidget);
  });

  testWidgets('a PDF with no name or page count is numbered, and counted as a file', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_pdf(name: 'a.pdf', pages: 1), _pdf()]));
    expect(find.text('PDF 2'), findsOneWidget);
    expect(find.text('2 FILES'), findsOneWidget);
  });

  testWidgets('as many PDFs as the page cap blocks adding more', (tester) async {
    await _pump(tester, ImportIntakeState(pages: List.generate(10, (i) => _pdf(name: '$i.pdf'))));
    expect(_enabled(tester, 'ai_import_add_more'), isFalse);
  });

  testWidgets('warns that PDFs over 10 pages may be too much for one go, and still imports them', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_pdf(name: 'a.pdf', pages: 6), _pdf(name: 'b.pdf', pages: 5)]));

    expect(find.byKey(const Key('ai_import_long_pdf_warning')), findsOneWidget);
    expect(find.textContaining('Over 10 pages, so it may be too much to import in one go'), findsOneWidget);
    expect(_enabled(tester, 'ai_import_upload'), isTrue);
  });

  testWidgets('warns about a short PDF with a lot of program in it, which is read in parts', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_pdf(name: 'a.pdf', pages: 3, textChars: kDenseImportTextChars + 1)]));
    expect(
      find.textContaining("There's a lot of program in this file, so it may be read a few weeks at a time"),
      findsOneWidget,
    );
  });

  testWidgets("with the lifter's own key, says a long program is read a few weeks at a time", (tester) async {
    SharedPreferences.setMockInitialValues({'ai_cloud_provider': 'gemini'});
    await _pump(
      tester,
      ImportIntakeState(pages: [_pdf(name: 'a.pdf', pages: 3, textChars: kDenseImportTextChars + 1)]),
      keys: {CloudAiProvider.gemini: 'AIza-test'},
    );
    await tester.pump();
    expect(find.textContaining('may be read a few weeks at a time'), findsOneWidget);
  });

  testWidgets('no warning for a short PDF with little text', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_pdf(name: 'a.pdf', pages: 3, textChars: 2000)]));
    expect(find.byKey(const Key('ai_import_long_pdf_warning')), findsNothing);
  });

  testWidgets('no length warning at 10 pages', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_pdf(name: 'a.pdf', pages: 10)]));
    expect(find.byKey(const Key('ai_import_long_pdf_warning')), findsNothing);
  });

  testWidgets('no length warning for images', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_image()]));
    expect(find.byKey(const Key('ai_import_long_pdf_warning')), findsNothing);
  });

  testWidgets('a full set of images blocks adding more', (tester) async {
    await _pump(tester, ImportIntakeState(pages: List.generate(8, (_) => _image())));
    expect(_enabled(tester, 'ai_import_add_more'), isFalse);
  });

  testWidgets('shows the last error', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_image()], error: 'PDFs can have up to 10 pages.'));
    expect(find.byKey(const Key('ai_import_error')), findsOneWidget);
    expect(find.text('PDFs can have up to 10 pages.'), findsOneWidget);
  });

  testWidgets('while an import is handed over the files are locked', (tester) async {
    await _pump(tester, ImportIntakeState(pages: [_image()], phase: ImportIntakePhase.submitting));
    expect(_enabled(tester, 'ai_import_upload'), isFalse);
    expect(tester.widget<IconButton>(find.byKey(const Key('ai_import_remove_0'))).onPressed, isNull);
  });

  testWidgets('the Import button submits', (tester) async {
    final intake = await _pump(tester, ImportIntakeState(pages: [_image()]));
    await tester.ensureVisible(find.byKey(const Key('ai_import_upload')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai_import_upload')));
    expect(intake.submits.count, 1);
  });
}
