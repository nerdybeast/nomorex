import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:nomorex/features/ai/models/ai_import_limits.dart';
import 'package:nomorex/features/ai/providers/ai_import_intake_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_runs_provider.dart';
import 'package:nomorex/features/ai/utils/import_file_check.dart';
import 'package:nomorex/features/ai/utils/import_file_picker.dart';
import 'package:nomorex/features/auth/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/ai_fakes.dart';

const _user = User(
  id: 'u1',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-01-15T00:00:00Z',
);

const _limits = AiImportLimits(maxImages: 3, maxPdfPages: 10, maxImageBytes: 7000000, maxPdfBytes: 1000);


XFile _png(String name, {int width = 40}) => XFile.fromData(
  img.encodePng(img.Image(width: width, height: 30)),
  name: name,
  path: name,
);

XFile _pdf(String name, String body) =>
    XFile.fromData(Uint8List.fromList(latin1.encode('%PDF-1.7\n$body\n%%EOF')), name: name, path: name);

class _FakePicker implements ImportFilePicker {
  List<XFile> images = [];
  List<XFile> pdfs = [];
  Object? error;

  @override
  bool get canTakePhoto => true;

  @override
  Future<XFile?> takePhoto() async {
    if (error != null) throw error!;
    return images.isEmpty ? null : images.first;
  }

  @override
  Future<List<XFile>> pickImages({required int limit}) async {
    if (error != null) throw error!;
    return images;
  }

  @override
  Future<List<XFile>> pickPdfs() async {
    if (error != null) throw error!;
    return pdfs;
  }
}

/// Takes the import instead of starting it, answering with [error].
class _StubRuns extends AiImportRunsNotifier {
  final started = <List<ImportPage>>[];
  final errors = <String?>[];

  @override
  Future<String?> start(List<ImportPage> pages, {String? requestedType}) async {
    started.add(pages);
    return errors.isEmpty ? null : errors.removeAt(0);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late _FakePicker picker;
  late _StubRuns runs;
  late ProviderContainer container;

  setUp(() {
    picker = _FakePicker();
    runs = _StubRuns();
    container = ProviderContainer(
      overrides: [
        currentAuthUserProvider.overrideWithValue(_user),
        aiImportLimitsProvider.overrideWith((ref) async => _limits),
        ...aiDeviceOverrides(),
        importFilePickerProvider.overrideWithValue(picker),
        aiImportRunsProvider.overrideWith(() => runs),
      ],
    );
    container.listen(aiImportIntakeProvider, (_, _) {});
  });

  tearDown(() => container.dispose());

  ImportIntakeState state() => container.read(aiImportIntakeProvider);
  AiImportIntakeNotifier notifier() => container.read(aiImportIntakeProvider.notifier);

  group('choosing images', () {
    test('adds picked images in order', () async {
      picker.images = [_png('a.png', width: 10), _png('b.png', width: 20)];
      await notifier().chooseImages();

      expect(state().pages, hasLength(2));
      expect(state().pages.every((p) => p.type == ImportFileType.png), isTrue);
      expect(img.decodePng(state().pages[1].bytes)!.width, 20);
      expect(state().error, isNull);
      expect(state().phase, ImportIntakePhase.selecting);
    });

    test('keeps only as many images as the cap allows and says so', () async {
      await notifier().addImages([_png('a.png'), _png('b.png'), _png('c.png'), _png('d.png')]);
      expect(state().pages, hasLength(3));
      expect(state().error, contains('up to 3 images'));

      await notifier().chooseImages();
      expect(state().pages, hasLength(3));
      expect(state().error, 'An import can have up to 3 images.');
    });

    test('skips a file that isn\'t an image and names it', () async {
      await notifier().addImages([
        _png('a.png'),
        XFile.fromData(Uint8List.fromList(utf8.encode('not an image')), name: 'notes.txt', path: 'notes.txt'),
      ]);
      expect(state().pages, hasLength(1));
      expect(state().error, '"notes.txt" isn\'t a JPEG, PNG or WebP image.');
    });

    test('reports a picker failure without changing the selection', () async {
      picker.error = Exception('denied');
      await notifier().takePhoto();
      expect(state().error, "Couldn't open the camera.");
      expect(state().pages, isEmpty);
    });

    test('removing a page keeps the rest in order', () async {
      await notifier().addImages([_png('a.png', width: 10), _png('b.png', width: 20), _png('c.png', width: 30)]);
      notifier().removeAt(0);
      expect(state().pages.map((p) => img.decodePng(p.bytes)!.width), [20, 30]);
    });
  });

  group('choosing PDFs', () {
    test('accepts a PDF within the limits, with its name and page count', () async {
      picker.pdfs = [_pdf('plan.pdf', '<< /Type /Pages /Count 4 >>')];
      await notifier().choosePdfs();
      expect(state().isPdf, isTrue);
      expect(state().error, isNull);
      expect(state().pages.single.name, 'plan.pdf');
      expect(state().pdfPageTotal, 4);
    });

    test('measures how much text a PDF shows, so a short but dense one is flagged', () async {
      // Compressed, as real PDFs store their pages, to fit the test's 1,000-byte cap.
      final stream = zlib.encode(latin1.encode('BT (${'x' * (kDenseImportTextChars + 1)}) Tj ET'));
      final body = [
        ...latin1.encode('%PDF-1.7\n<< /Type /Pages /Count 3 >>\n1 0 obj << /Filter /FlateDecode >> stream\n'),
        ...stream,
        ...latin1.encode('\nendstream\n%%EOF'),
      ];
      picker.pdfs = [XFile.fromData(Uint8List.fromList(body), name: 'plan.pdf', path: 'plan.pdf')];
      await notifier().choosePdfs();
      expect(state().pages.single.pdfTextChars, kDenseImportTextChars + 1);
      expect(state().isDensePdf, isTrue);
      expect(state().isLongPdf, isFalse);
    });

    test('adds several PDFs in natural name order, after any already chosen', () async {
      await notifier().addPdfs([_pdf('intro.pdf', '<< /Type /Pages /Count 1 >>')]);
      picker.pdfs = [
        _pdf('week 10.pdf', '<< /Type /Pages /Count 1 >>'),
        _pdf('week 2.pdf', '<< /Type /Pages /Count 2 >>'),
        _pdf('week 1.pdf', '<< /Type /Pages /Count 1 >>'),
      ];
      await notifier().choosePdfs();
      expect(state().pages.map((p) => p.name), ['intro.pdf', 'week 1.pdf', 'week 2.pdf', 'week 10.pdf']);
      expect(state().pdfPageTotal, 5);
      expect(state().pdfPagesKnown, isTrue);
      expect(state().error, isNull);
    });

    test('the page cap covers the whole import: the file that goes over is refused', () async {
      await notifier().addPdfs([
        _pdf('a.pdf', '<< /Type /Pages /Count 6 >>'),
        _pdf('b.pdf', '<< /Type /Pages /Count 5 >>'),
        _pdf('c.pdf', '<< /Type /Pages /Count 4 >>'),
      ]);
      expect(state().pages.map((p) => p.name), ['a.pdf', 'c.pdf']);
      expect(state().error, 'PDFs can have up to 10 pages in total, and "b.pdf" would make 11. It wasn\'t added.');
    });

    test('no more files than the page cap, even when page counts are unknown', () async {
      await notifier().addPdfs([for (var i = 1; i <= 11; i++) _pdf('$i.pdf', '')]);
      expect(state().pages, hasLength(10));
      expect(state().pdfPagesKnown, isFalse);
      expect(state().error, 'PDFs can have up to 10 pages in total. "11.pdf" wasn\'t added.');
    });

    test('a bad file in a batch is skipped and the rest are kept', () async {
      await notifier().addPdfs([
        _pdf('a.pdf', ''),
        _pdf('b.pdf', 'trailer << /Encrypt 3 0 R >>'),
        _pdf('c.pdf', ''),
      ]);
      expect(state().pages.map((p) => p.name), ['a.pdf', 'c.pdf']);
      expect(state().error, contains('password protected'));
    });

    test('the same file picked twice is added once', () async {
      await notifier().addPdfs([_pdf('a.pdf', '')]);
      await notifier().addPdfs([_pdf('a.pdf', '')]);
      expect(state().pages, hasLength(1));
      expect(state().error, '"a.pdf" is already added.');
    });

    test('refuses a file over the size limit before reading it', () async {
      await notifier().addPdfs([XFile.fromData(Uint8List(5000), name: 'big.pdf', path: 'big.pdf')]);
      expect(state().pages, isEmpty);
      expect(state().error, allOf(startsWith('PDFs can be up to '), contains('"big.pdf" is ')));
    });

    test('refuses a file that isn\'t really a PDF', () async {
      await notifier().addPdfs([_png('scan.pdf')]);
      expect(state().error, '"scan.pdf" isn\'t a PDF.');
    });

    test('refuses a password-protected PDF', () async {
      await notifier().addPdfs([_pdf('locked.pdf', 'trailer << /Encrypt 3 0 R >>')]);
      expect(state().error, contains('password protected'));
      expect(state().pages, isEmpty);
    });

    test('refuses a PDF over the page limit, naming both numbers', () async {
      await notifier().addPdfs([_pdf('long.pdf', '<< /Type /Pages /Count 14 >>')]);
      expect(state().error, 'PDFs can have up to 10 pages in total, and "long.pdf" has 14.');
    });
  });

  group('dropped files', () {
    test('PDFs go through the PDF checks, images through the image ones', () async {
      await notifier().addDropped([_pdf('week 2.pdf', ''), _pdf('week 1.pdf', '')]);
      expect(state().pages.map((p) => p.name), ['week 1.pdf', 'week 2.pdf']);

      notifier().reset();
      await notifier().addDropped([_png('a.png'), _png('b.PNG')]);
      expect(state().pages, hasLength(2));
      expect(state().hasImages, isTrue);
    });

    test('a mix of PDFs and images is refused, adding nothing', () async {
      await notifier().addDropped([_pdf('plan.pdf', ''), _png('a.png')]);
      expect(state().pages, isEmpty);
      expect(state().error, contains('Drop either PDFs or images.'));
    });
  });

  group('PDFs or images, never both', () {
    test('images can\'t be added to PDFs', () async {
      await notifier().addPdfs([_pdf('plan.pdf', '')]);
      picker.images = [_png('a.png')];
      await notifier().chooseImages();
      expect(state().isPdf, isTrue);
      expect(state().error, 'An import is either PDFs or up to 3 images, not both. Remove the PDFs to add images.');
    });

    test('PDFs can\'t be added to images', () async {
      await notifier().addImages([_png('a.png')]);
      picker.pdfs = [_pdf('plan.pdf', '')];
      await notifier().choosePdfs();
      expect(state().hasImages, isTrue);
      expect(state().isPdf, isFalse);
      expect(state().error, contains('Remove the images to add PDFs.'));
    });
  });

  group('submit', () {
    test('hands the files to a new run and clears them for the next import', () async {
      await notifier().addImages([_png('a.png'), _png('b.png')]);
      await notifier().submit();
      expect(runs.started.single, hasLength(2));
      expect(state().pages, isEmpty);
      expect(state().phase, ImportIntakePhase.selecting);
      expect(state().error, isNull);
    });

    test('a refusal keeps the files and says why', () async {
      const refusal = "You're running as many imports as you can at once. Wait for one to finish, then try again.";
      runs.errors.add(refusal);
      await notifier().addImages([_png('a.png')]);
      await notifier().submit();
      expect(state().pages, hasLength(1), reason: 'the selection survives for a retry');
      expect(state().error, refusal);
    });

    test('does nothing with no files', () async {
      await notifier().submit();
      expect(runs.started, isEmpty);
    });
  });
}
