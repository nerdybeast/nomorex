import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/providers/auth_provider.dart';
import '../models/ai_import_job.dart';
import '../models/ai_import_limits.dart';
import '../models/import_page.dart';
import '../utils/genkit_call.dart';
import '../utils/import_file_check.dart';
import '../utils/import_file_picker.dart';
import '../utils/import_image_prep.dart';
import 'ai_import_path_provider.dart';
import 'ai_import_runs_provider.dart';

export '../models/import_page.dart';

part 'ai_import_intake_provider.g.dart';

/// The private bucket import files go to, at `{user_id}/{import_id}/{file}`.
const kAiImportBucket = 'ai-imports';

/// PDFs adding up to more pages than this are still taken, with a warning:
/// the reply is capped, so a long program is read in parts with the lifter's
/// own key and may not fit at all on the hosted path. Dense pages fill the
/// reply long before this, which [ImportIntakeState.isDensePdf] catches.
const kLongPdfPages = 10;

@riverpod
ImportFilePicker importFilePicker(Ref ref) => ImportFilePicker();

/// The file caps, read so files can be refused before upload. Not user data,
/// but re-read on sign-in anyway, since the row is only visible to
/// authenticated users.
@Riverpod(keepAlive: true)
Future<AiImportLimits> aiImportLimits(Ref ref) async {
  ref.watch(currentAuthUserProvider);
  final row = await Supabase.instance.client
      .from('ai_import_limits')
      .select('enabled, max_images, max_pdf_pages, max_image_bytes, max_pdf_bytes, max_job_seconds')
      .single();
  return AiImportLimits.fromJson(row);
}

/// Where the files being chosen are: [preparing] while picked images are
/// shrunk or PDFs checked, [submitting] while the import is handed to
/// [AiImportRunsNotifier] (which may first check the hosted caps).
enum ImportIntakePhase { selecting, preparing, submitting }

class ImportIntakeState {
  const ImportIntakeState({this.pages = const [], this.phase = ImportIntakePhase.selecting, this.error});

  final List<ImportPage> pages;
  final ImportIntakePhase phase;

  /// The last refusal or failure, worded for the user.
  final String? error;

  /// An import is all PDFs or all images, never a mix.
  bool get isPdf => pages.isNotEmpty && pages.every((p) => p.type == ImportFileType.pdf);
  bool get hasImages => pages.any((p) => p.type.isImage);

  /// The PDFs' pages added up, counting only the ones whose count is known.
  int get pdfPageTotal => pages.fold(0, (sum, p) => sum + (p.pdfPages ?? 0));

  /// Whether every PDF's page count is known, so [pdfPageTotal] is exact.
  bool get pdfPagesKnown => isPdf && pages.every((p) => p.pdfPages != null);
  bool get isLongPdf => isPdf && pdfPageTotal > kLongPdfPages;

  /// The PDFs' text added up, counting only the ones it could be read from.
  int get pdfTextTotal => pages.fold(0, (sum, p) => sum + (p.pdfTextChars ?? 0));

  /// More text than one reply has room for, however few the pages: the
  /// 3-page, 20-week program in #245 was.
  bool get isDensePdf => isPdf && pdfTextTotal > kDenseImportTextChars;

  /// Too much, by pages or by text, to be sure of reading in one reply.
  bool get mayNotFitOneReply => isLongPdf || isDensePdf;
  bool get isBusy => phase != ImportIntakePhase.selecting;
  int get totalBytes => pages.fold(0, (sum, p) => sum + p.bytes.length);

  /// What the chosen files are called in the Import button: "3 photos".
  String get filesLabel => importSourceOf(pages).isPdf
      ? (pages.length == 1 ? '1 PDF' : '${pages.length} PDFs')
      : (pages.length == 1 ? '1 photo' : '${pages.length} photos');

  /// Every change replaces [error]: a message only describes the last action.
  ImportIntakeState next({List<ImportPage>? pages, ImportIntakePhase? phase, String? error}) =>
      ImportIntakeState(pages: pages ?? this.pages, phase: phase ?? this.phase, error: error);
}

/// Picks and checks the files for the next import, then hands them to
/// [AiImportRunsNotifier] and starts empty again, so another can follow.
///
/// Every check here is for the user's benefit: it names the limit before an
/// upload is wasted. The server enforces the same rules on the bytes (#82),
/// and the bucket's insert policy runs `ai_import_check()` on every file.
@riverpod
class AiImportIntakeNotifier extends _$AiImportIntakeNotifier {
  @override
  ImportIntakeState build() {
    ref.watch(currentAuthUserProvider);
    return const ImportIntakeState();
  }

  // ---------------------------------------------------------------------------
  // Choosing files
  // ---------------------------------------------------------------------------

  Future<void> takePhoto() async {
    if (await _blockedFromAddingImages()) return;
    final XFile? photo;
    try {
      photo = await ref.read(importFilePickerProvider).takePhoto();
    } catch (e) {
      debugPrint('[ai_import] camera failed: $e');
      state = state.next(error: "Couldn't open the camera.");
      return;
    }
    if (photo != null) await addImages([photo]);
  }

  Future<void> chooseImages() async {
    if (await _blockedFromAddingImages()) return;
    final limits = await ref.read(aiImportIntakeLimitsProvider.future);
    final List<XFile> picked;
    try {
      picked = await ref.read(importFilePickerProvider).pickImages(limit: limits.maxImages - state.pages.length);
    } catch (e) {
      debugPrint('[ai_import] image picker failed: $e');
      state = state.next(error: "Couldn't open your photos.");
      return;
    }
    if (picked.isNotEmpty) await addImages(picked);
  }

  /// Adds files dropped onto the import panel: PDFs or images, by name, never
  /// both. A folder or an unnamed file is skipped; the checks after that are
  /// the pickers' own.
  Future<void> addDropped(List<XFile> dropped) async {
    if (dropped.isEmpty || state.isBusy) return;
    bool isPdf(XFile f) => f.name.toLowerCase().endsWith('.pdf');
    final pdfs = dropped.where(isPdf).toList();
    final images = dropped.where((f) => !isPdf(f)).toList();
    if (pdfs.isNotEmpty && images.isNotEmpty) {
      state = state.next(error: await _mixMessage('Drop either PDFs or images.'));
      return;
    }
    if (pdfs.isNotEmpty) return addPdfs(pdfs);
    return addImages(images);
  }

  Future<void> choosePdfs() async {
    if (state.isBusy) return;
    if (state.hasImages) {
      state = state.next(error: await _mixMessage('Remove the images to add PDFs.'));
      return;
    }
    final limits = await ref.read(aiImportIntakeLimitsProvider.future);
    if (state.pages.length >= limits.maxPdfPages) {
      state = state.next(error: 'PDFs can have up to ${limits.maxPdfPages} pages in total.');
      return;
    }
    final List<XFile> picked;
    try {
      picked = await ref.read(importFilePickerProvider).pickPdfs();
    } catch (e) {
      debugPrint('[ai_import] file picker failed: $e');
      state = state.next(error: "Couldn't open your files.");
      return;
    }
    if (picked.isNotEmpty) await addPdfs(picked);
  }

  Future<bool> _blockedFromAddingImages() async {
    if (state.isBusy) return true;
    if (state.isPdf) {
      state = state.next(error: await _mixMessage('Remove the PDFs to add images.'));
      return true;
    }
    final limits = await ref.read(aiImportIntakeLimitsProvider.future);
    if (state.pages.length >= limits.maxImages) {
      state = state.next(error: 'An import can have up to ${limits.maxImages} images.');
      return true;
    }
    return false;
  }

  Future<String> _mixMessage(String fix) async {
    final limits = await ref.read(aiImportIntakeLimitsProvider.future);
    return 'An import is either PDFs or up to ${limits.maxImages} images, not both. $fix';
  }

  /// Adds picked images in order, preparing each one. Images that can't be
  /// used are skipped, and the last problem is reported.
  Future<void> addImages(List<XFile> picked) async {
    if (state.isBusy) return;
    if (state.isPdf) {
      state = state.next(error: await _mixMessage('Remove the PDFs to add images.'));
      return;
    }
    final limits = await ref.read(aiImportIntakeLimitsProvider.future);
    final room = limits.maxImages - state.pages.length;
    String? error;
    var accepted = picked;
    if (picked.length > room) {
      accepted = picked.take(max(room, 0)).toList();
      error = room <= 0
          ? 'An import can have up to ${limits.maxImages} images.'
          : 'An import can have up to ${limits.maxImages} images, so only the first $room were added.';
    }

    state = state.next(phase: ImportIntakePhase.preparing);
    final pages = [...state.pages];
    var total = state.totalBytes;
    for (final file in accepted) {
      final PreparedImage prepared;
      try {
        prepared = await prepareImportImage(await file.readAsBytes(), maxBytes: limits.maxImageBytes);
      } catch (e) {
        debugPrint('[ai_import] preparing ${file.name} failed: $e');
        error = '${_fileName(file, capitalize: true)} couldn\'t be read.';
        continue;
      }
      final bytes = prepared.bytes;
      if (bytes == null) {
        error = switch (prepared.failure!) {
          ImagePrepFailure.unsupported => '${_fileName(file, capitalize: true)} isn\'t a JPEG, PNG or WebP image.',
          ImagePrepFailure.heic =>
            '${_fileName(file, capitalize: true)} is a HEIC photo this device can\'t convert. '
                'Save it as a JPEG and try again.',
          ImagePrepFailure.tooLarge =>
            'Images can be up to ${formatMegabytes(limits.maxImageBytes)}, '
                'and ${_fileName(file)} is still larger after shrinking it.',
        };
        continue;
      }
      if (total + bytes.length > limits.maxTotalBytes) {
        error =
            'An import can be up to ${formatMegabytes(limits.maxTotalBytes)} in total. '
            '${_fileName(file, capitalize: true)} wasn\'t added.';
        continue;
      }
      total += bytes.length;
      pages.add(ImportPage(type: prepared.type!, bytes: bytes));
    }
    state = state.next(pages: pages, phase: ImportIntakePhase.selecting, error: error);
  }

  /// Adds picked PDFs, sorted by name in natural order ("week 2" before
  /// "week 10"), after any already chosen. Each is checked on its own; one
  /// that can't be used is skipped, and the last problem is reported.
  ///
  /// The page cap covers the whole import, not each file: the model's output
  /// budget is per import, so ten one-page PDFs and one ten-page PDF cost
  /// about the same. A PDF has at least one page, so the cap also bounds
  /// the number of files.
  Future<void> addPdfs(List<XFile> picked) async {
    if (state.isBusy) return;
    if (state.hasImages) {
      state = state.next(error: await _mixMessage('Remove the images to add PDFs.'));
      return;
    }
    final limits = await ref.read(aiImportIntakeLimitsProvider.future);
    final sizeLimit = 'PDFs can be up to ${formatMegabytes(limits.maxPdfBytes)}';
    final pageLimit = 'PDFs can have up to ${limits.maxPdfPages} pages in total';
    final sorted = [...picked]..sort((a, b) => compareNatural(a.name, b.name));

    state = state.next(phase: ImportIntakePhase.preparing);
    final pages = [...state.pages];
    var total = state.totalBytes;
    var pageTotal = state.pdfPageTotal;
    String? error;
    for (final file in sorted) {
      if (pages.length >= limits.maxPdfPages) {
        error = '$pageLimit. ${_fileName(file, capitalize: true)} wasn\'t added.';
        continue;
      }
      // Checked before reading, so an enormous file is never loaded.
      final length = await file.length();
      if (length > limits.maxPdfBytes) {
        error = '$sizeLimit, and ${_fileName(file)} is ${formatMegabytes(length)}.';
        continue;
      }
      if (file.name.isNotEmpty && pages.any((p) => p.name == file.name && p.bytes.length == length)) {
        error = '${_fileName(file, capitalize: true)} is already added.';
        continue;
      }

      final Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (e) {
        debugPrint('[ai_import] reading ${file.name} failed: $e');
        error = '${_fileName(file, capitalize: true)} couldn\'t be read.';
        continue;
      }
      if (detectImportFileType(bytes) != ImportFileType.pdf) {
        error = '${_fileName(file, capitalize: true)} isn\'t a PDF.';
        continue;
      }
      if (bytes.length > limits.maxPdfBytes) {
        error = '$sizeLimit, and ${_fileName(file)} is ${formatMegabytes(bytes.length)}.';
        continue;
      }
      if (isEncryptedPdf(bytes)) {
        error = '${_fileName(file, capitalize: true)} is password protected. Remove the password and try again.';
        continue;
      }
      final count = countPdfPages(bytes);
      if (count != null && pageTotal + count > limits.maxPdfPages) {
        error = pages.isEmpty
            ? '$pageLimit, and ${_fileName(file)} has $count.'
            : '$pageLimit, and ${_fileName(file)} would make ${pageTotal + count}. It wasn\'t added.';
        continue;
      }
      if (total + bytes.length > limits.maxTotalBytes) {
        error =
            'An import can be up to ${formatMegabytes(limits.maxTotalBytes)} in total. '
            '${_fileName(file, capitalize: true)} wasn\'t added.';
        continue;
      }
      total += bytes.length;
      pageTotal += count ?? 0;
      pages.add(
        ImportPage(
          type: ImportFileType.pdf,
          bytes: bytes,
          name: file.name.isEmpty ? null : file.name,
          pdfPages: count,
          pdfTextChars: estimatePdfTextChars(bytes),
        ),
      );
    }
    state = state.next(pages: pages, phase: ImportIntakePhase.selecting, error: error);
  }

  void removeAt(int index) {
    if (state.isBusy || index < 0 || index >= state.pages.length) return;
    state = state.next(pages: [...state.pages]..removeAt(index));
  }

  /// Back to no files.
  void reset() {
    if (state.isBusy) return;
    state = const ImportIntakeState();
  }

  /// Starts the import of the chosen files ([AiImportRunsNotifier.start]) and,
  /// once it's under way, clears them for the next one. A refusal before it
  /// starts keeps them, with the reason.
  Future<void> submit({String? requestedType}) async {
    if (state.pages.isEmpty || state.isBusy) return;
    final pages = state.pages;
    state = state.next(phase: ImportIntakePhase.submitting);
    // Kept while the caps are checked, in case the screen closes meanwhile.
    final link = ref.keepAlive();
    final String? error;
    try {
      error = await ref.read(aiImportRunsProvider.notifier).start(pages, requestedType: requestedType);
    } finally {
      link.close();
    }
    state = error == null ? const ImportIntakeState() : state.next(phase: ImportIntakePhase.selecting, error: error);
  }
}

/// Starts the AI run over files already uploaded for [importId] and returns
/// its job ID. Runs it again when the import has a ready or failed job, which
/// is how a re-run as the other type works. Throws [GenkitFlowException].
Future<String> callStartAiImport(String importId, {String? requestedType, ImportSource? source}) async {
  final result = await callGenkitFlow(Supabase.instance.client.functions, 'startAiImport', {
    'importId': importId,
    'requestedType': ?requestedType,
    'source': ?source?.toJson(),
  });
  return (result as Map)['jobId'] as String;
}

/// A file's name in quotes for a message, or "that file" when the platform
/// gave it none.
String _fileName(XFile file, {bool capitalize = false}) {
  if (file.name.isNotEmpty) return '"${file.name}"';
  return capitalize ? 'That file' : 'that file';
}

/// A random (version 4) UUID, which the bucket policy requires as the import
/// folder name.
String newImportId([Random? random]) {
  final r = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
