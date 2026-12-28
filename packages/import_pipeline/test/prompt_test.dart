// Ported from supabase/functions/ai/ai_import/prompt_test.ts.
import 'dart:io';

import 'package:import_pipeline/import_pipeline.dart';
import 'package:test/test.dart';

void main() {
  test('the catalog lists active exercises with their aliases, and leaves retired ones out', () {
    expect(
      catalogLines(const [
        CatalogExercise(id: 'cj', name: 'Clean & Jerk', aliases: ['C&J', 'Clean and Jerk'], isPredefined: true),
        CatalogExercise(id: 'sq', name: 'Back Squat', isPredefined: true),
        CatalogExercise(id: 'old', name: 'Old Lift', isPredefined: true, retiredAt: '2026-11-01T00:00:00Z'),
        CatalogExercise(id: 'mine', name: 'Dude Pulls'),
      ]),
      ['Clean & Jerk (also: C&J, Clean and Jerk)', 'Back Squat', 'Dude Pulls'],
    );
  });

  test('the prompt asks for a description, copied or else written and marked', () {
    for (final phrase in ['"description": string', '"descriptionGenerated": true', 'at most 200 characters']) {
      expect(kImportSystemPrompt, contains(phrase));
    }
  });

  test('the plan prompt and the part instructions match the hosted function word for word', () {
    final ts = File('../../supabase/functions/ai/ai_import/prompt.ts').readAsStringSync();
    expect(ts, contains(kImportPlanPrompt));
    // The parts are built from pieces there; check the wording of each.
    for (final piece in [
      'This program is too long for one reply, so it is read in parts. ',
      "counting the program's weeks from 1 in order across every page and file, ",
      'and leave out every other week. When days are only numbered, week N is Day 7N-6 to Day 7N; ',
      'when columns are dated sessions, week N is the Nth date. ',
      'Give each week its "label" as the file names it. "unstructured" holds only content from these weeks.',
      ' Omit "title", "description" and "descriptionGenerated": they were read with week 1, ',
      'and the introduction is not repeated in "unstructured" either.',
      'Count the weeks and exercise lines in the attached files.',
    ]) {
      expect(ts, contains(piece));
    }
  });

  test('the PR prompt matches the hosted function word for word', () {
    final ts = File('../../supabase/functions/ai/ai_import/pr_prompt.ts').readAsStringSync();
    expect(ts, contains('`$kPrImportSystemPrompt`'));
    expect(ts, contains('Find the PRs in the attached files.'));
    expect(buildPrImportUserPrompt(['Back Squat']), 'Exercise catalog:\nBack Squat\n\nFind the PRs in the attached files.');
  });

  test('the hosted function reads in parts on the same thresholds', () {
    final ts = File('../../supabase/functions/ai/ai_import/parts.ts').readAsStringSync();
    expect(ts, contains('DENSE_TEXT_CHARS = $kDenseImportTextChars;'));
    expect(ts, contains('MAX_IMPORT_CALLS = $kMaxImportCalls;'));
  });

  test('the user prompt lists the catalog and passes on a requested type', () {
    expect(buildImportUserPrompt(['Back Squat', 'Snatch']), startsWith('Exercise catalog:\nBack Squat\nSnatch\n\n'));
    expect(buildImportUserPrompt(['Back Squat'], ImportType.program), startsWith('The user has said this file is a program.'));
  });

  test('a catalog row from Supabase reads with its aliases', () {
    final e = CatalogExercise.fromJson({
      'id': 'cj',
      'name': 'Clean & Jerk',
      'aliases': ['C&J'],
      'is_predefined': true,
      'retired_at': null,
      'created_at': '2026-01-01T00:00:00Z',
    });
    expect([e.name, e.aliases, e.isPredefined, e.retiredAt], ['Clean & Jerk', ['C&J'], true, null]);
  });
}
