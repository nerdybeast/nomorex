import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/models/ai_import_job.dart';
import 'package:nomorex/features/ai/models/import_list_item.dart';
import 'package:nomorex/features/ai/models/import_page.dart';
import 'package:nomorex/features/ai/providers/ai_import_runs_provider.dart';
import 'package:nomorex/features/ai/utils/import_file_check.dart';

final _now = DateTime(2026, 11, 29, 12);

AiImportJob _job(
  String importId,
  String status, {
  String provider = 'hosted',
  String? code,
  Duration age = const Duration(minutes: 1),
  ImportSource? source,
  String? resultTitle,
  String? savedName,
}) => AiImportJob(
  id: 'job-$importId',
  importId: importId,
  status: status,
  startedAt: _now.subtract(age),
  provider: provider,
  failureCode: code,
  source: source,
  resultTitle: resultTitle,
  savedName: savedName,
);

ImportListItem _one(AiImportJob job, {Map<String, ImportRun> runs = const {}, Set<String> cached = const {}}) =>
    importListItems(jobs: [job], runs: runs, cachedIds: cached, now: _now, maxJobSeconds: 180).single;

void main() {
  group('where an import ended up', () {
    test('each stored status has its state', () {
      expect(_one(_job('a', 'ready')).state, ImportItemState.ready);
      expect(_one(_job('a', 'accepted')).state, ImportItemState.saved);
      expect(_one(_job('a', 'failed', code: 'model_error')).state, ImportItemState.failed);
      expect(_one(_job('a', 'cancelled')).state, ImportItemState.cancelled);
      expect(_one(_job('a', 'discarded')).state, ImportItemState.discarded);
      expect(_one(_job('a', 'processing')).state, ImportItemState.reading);
    });

    test('a hosted import past its deadline failed; an own-key one stopped', () {
      const old = Duration(minutes: 10);
      expect(_one(_job('a', 'processing', age: old)).state, ImportItemState.failed);
      // An own-key run has 20 minutes: a long program is read in parts.
      expect(_one(_job('a', 'processing', provider: 'gemini', age: old)).state, ImportItemState.reading);
      const dead = Duration(minutes: 21);
      expect(_one(_job('a', 'processing', provider: 'gemini', age: dead)).state, ImportItemState.stopped);
      expect(_one(_job('a', 'failed', provider: 'gemini', code: 'abandoned')).state, ImportItemState.stopped);
    });

    test("an own-key run whose files are here but isn't running here was cut short", () {
      final job = _job('a', 'processing', provider: 'gemini');
      expect(_one(job, cached: {'a'}).state, ImportItemState.stopped);
      expect(_one(job).state, ImportItemState.reading, reason: 'still running on another device');
      final running = ImportRun(
        importId: 'a',
        pages: [ImportPage(type: ImportFileType.jpeg, bytes: Uint8List(3))],
        phase: ImportRunPhase.reading,
        startedAt: _now,
        provider: CloudAiProvider.gemini,
        jobId: 'job-a',
      );
      expect(_one(job, cached: {'a'}, runs: {'a': running}).state, ImportItemState.reading);
    });

    test('a replaced run is never listed, and a run with no job yet is', () {
      final upload = ImportRun(
        importId: 'b',
        pages: [ImportPage(type: ImportFileType.jpeg, bytes: Uint8List(3))],
        phase: ImportRunPhase.uploading,
        startedAt: _now,
      );
      final items = importListItems(
        jobs: [_job('a', 'replaced')],
        runs: {'b': upload},
        cachedIds: const {},
        now: _now,
        maxJobSeconds: 180,
      );
      expect(items.map((i) => (i.importId, i.state)), [('b', ImportItemState.uploading)]);
      expect(items.single.statusLabel, 'Uploading');
    });

    test('newest first', () {
      final items = importListItems(
        jobs: [_job('old', 'accepted', age: const Duration(days: 3)), _job('new', 'ready')],
        runs: const {},
        cachedIds: const {},
        now: _now,
        maxJobSeconds: 180,
      );
      expect(items.map((i) => i.importId), ['new', 'old']);
    });
  });

  group('what an import is called', () {
    test('an untitled import carries when it started; a titled one does not', () {
      const photos = ImportSource(isPdf: false, count: 3);
      expect(_one(_job('a', 'processing', source: photos)).name, startsWith('3 photos · '));
      expect(_one(_job('a', 'processing', source: photos, age: const Duration(days: 3))).name, '3 photos · Nov 26');
      expect(_one(_job('a', 'ready', source: photos, resultTitle: 'Block A')).name, 'Block A');
    });

    test('what it was saved as, else the title it was read with, else its files', () {
      const pdfs = ImportSource(isPdf: true, count: 4, names: ['week-1.pdf', 'week-2.pdf']);
      expect(_job('a', 'accepted', source: pdfs, resultTitle: 'Block A', savedName: 'My block').displayName, 'My block');
      expect(_job('a', 'ready', source: pdfs, resultTitle: 'Block A').displayName, 'Block A');
      expect(_job('a', 'processing', source: pdfs).displayName, 'week-1.pdf + 3 more');
      expect(_job('a', 'processing', source: const ImportSource(isPdf: false, count: 3)).displayName, '3 photos');
      expect(_job('a', 'processing', source: const ImportSource(isPdf: true, count: 1)).displayName, '1 PDF');
      expect(_job('a', 'processing').displayName, 'Import');
    });

    test('the file summary round-trips, and an unknown one is ignored', () {
      const source = ImportSource(isPdf: true, count: 2, names: ['a.pdf', 'b.pdf']);
      final back = ImportSource.fromJson(source.toJson())!;
      expect((back.isPdf, back.count), (true, 2));
      expect(back.names, ['a.pdf', 'b.pdf']);
      expect(ImportSource.fromJson({'kind': 'spreadsheets', 'count': 1}), isNull);
      expect(ImportSource.fromJson(null), isNull);
    });
  });

  test('who read it, and what can be done about it', () {
    final hosted = _one(_job('a', 'failed', code: 'model_error'));
    expect(hosted.readBy, 'NoMoreX AI');
    expect(hosted.canTryAgain, isTrue, reason: 'its files are still uploaded');
    expect(hosted.canDiscard, isTrue);

    final ownKey = _one(_job('b', 'cancelled', provider: 'anthropic'));
    expect(ownKey.readBy, 'Claude, your key');
    expect(ownKey.canTryAgain, isFalse, reason: "this device doesn't have the files");
    expect(_one(_job('b', 'cancelled', provider: 'anthropic'), cached: {'b'}).canTryAgain, isTrue);

    expect(_one(_job('c', 'processing')).canCancel, isTrue);
    expect(_one(_job('c', 'accepted')).canDiscard, isFalse);
  });

  test('filters', () {
    expect(ImportFilter.running.matches(ImportItemState.uploading), isTrue);
    expect(ImportFilter.toReview.matches(ImportItemState.ready), isTrue);
    expect(ImportFilter.failed.matches(ImportItemState.stopped), isTrue);
    expect(ImportFilter.failed.matches(ImportItemState.cancelled), isFalse, reason: "the lifter's own stop isn't a failure");
    expect(ImportFilter.failed.matches(ImportItemState.saved), isFalse);
  });
}
