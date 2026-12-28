import 'dart:convert';
import 'dart:io';

import 'package:import_pipeline/import_pipeline.dart';
import 'package:test/test.dart';

const catalog = [CatalogExercise(id: 'squat', name: 'Back Squat'), CatalogExercise(id: 'front', name: 'Front Squat')];

/// The cases the hosted function runs too (`prs_test.ts`), so the two copies
/// can't drift apart.
void main() {
  final cases = jsonDecode(File('../../supabase/functions/ai/ai_import/prs_cases.json').readAsStringSync()) as List;
  for (final c in cases.cast<Json>()) {
    test('PRs: ${c['name']}', () {
      final out = normalizeImportResult(c['raw'], catalog, ImportType.prs);
      if (c['kind'] case final kind?) {
        return expect(out, kind == 'none' ? isA<NormalizeNoWorkout>() : isA<NormalizeInvalid>());
      }
      final ok = out as NormalizeOk;
      final prs = (ok.result['prs'] as List).cast<Json>();
      expect([ok.detectedType, ok.result['type'], ok.result['prCount']], [ImportType.prs, 'prs', prs.length]);
      for (final key in ['prs', 'notImported', 'flags']) {
        if (c[key] != null) expect(ok.result[key], c[key]);
      }
      if (c['dates'] != null) {
        expect([
          for (final p in prs) [p['date'], p['dateApproximate'] ?? false],
        ], c['dates']);
      }
    });
  }
}
