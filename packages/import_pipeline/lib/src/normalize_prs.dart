part of 'normalize.dart';

// PRs (#251). Ported in step with supabase/functions/ai/ai_import/prs.ts: both
// run the cases in supabase/functions/ai/ai_import/prs_cases.json. The result:
//
// { schemaVersion: 4, type: 'prs', prCount,
//   prs: [{ name, match, weight, unit?, reps, date?, dateText?,
//     dateApproximate?, dateOptions?: { mdy, dmy }, note?, text? }],
//   notImported: [{ text, reason }],
//   flags: { handwritten, needsUnit, needsDateOrder, uncertainExercises } }
//
// `date` is an ISO day. `dateApproximate` marks one filled in from a month or
// a year. A numeric date that reads two ways has `dateOptions` and no `date`,
// for the lifter to settle once for the whole file.

const _notImportedReasons = ['estimated', 'goal', 'percentage', 'no_weight', 'unreadable', 'other'];

final _isoDate = RegExp(r'(?<!\d)(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)');
final _numericDate = RegExp(r'(?<!\d)(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?!\d)');
final _monthYear = RegExp(r'^(\d{1,2})[-/.](\d{4})$');
final _dayMonth = RegExp(r'^\d{1,2}[-/.]\d{1,2}$');
final _modelDate = RegExp(r'^(\d{4})(?:-(\d{1,2})(?:-(\d{1,2}))?)?$');

/// The day as "2024-03-04", or null when there's no such day or the year
/// can't be a PR's.
String? _isoDay(int year, int month, int day) {
  if (year < 1950 || year > 2100) return null;
  final d = DateTime.utc(year, month, day);
  if (d.year != year || d.month != month || d.day != day) return null;
  return '$year-${'$month'.padLeft(2, '0')}-${'$day'.padLeft(2, '0')}';
}

typedef _PrDate = ({String? date, bool approximate, String? mdy, String? dmy});

/// Reads a date from the printed [text], or else from the model's [date].
/// Both [mdy] and [dmy] are set when the numbers read as two different days.
_PrDate _parsePrDate(String? text, String? date) {
  _PrDate exact(String? d) => (date: d, approximate: false, mdy: null, dmy: null);
  if (text != null) {
    if (_isoDate.firstMatch(text) case final m?) {
      return exact(_isoDay(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
    }
    if (_numericDate.firstMatch(text) case final m?) {
      final a = int.parse(m[1]!);
      final b = int.parse(m[2]!);
      final y = int.parse(m[3]!);
      final year = m[3]!.length == 4 ? y : (y < 70 ? 2000 + y : 1900 + y);
      final mdy = _isoDay(year, a, b);
      final dmy = _isoDay(year, b, a);
      return (date: null, approximate: false, mdy: mdy, dmy: dmy);
    }
    if (_monthYear.firstMatch(text) case final m?) {
      return (date: _isoDay(int.parse(m[2]!), int.parse(m[1]!), 1), approximate: true, mdy: null, dmy: null);
    }
    // No year printed, so any year the model gives is a guess.
    if (_dayMonth.hasMatch(text)) return exact(null);
  }
  final m = date == null ? null : _modelDate.firstMatch(date);
  if (m == null) return exact(null);
  return (
    date: _isoDay(int.parse(m[1]!), int.parse(m[2] ?? '1'), int.parse(m[3] ?? '1')),
    approximate: m[3] == null,
    mdy: null,
    dmy: null,
  );
}

NormalizeOutcome _normalizePrs(Json raw, _Context ctx) {
  final prs = <Json>[];
  final dates = <_PrDate>[];
  final notImported = <Json>[];
  final seen = <String>{};

  for (final item in _asObjects(raw['prs'])) {
    final name = _asText(item['name']);
    final text = _asText(item['text']);
    final weight = _parseValue(item['weight']);
    final reps = _parseValue(item['reps']);
    final repsRead = !_isPresent(item['reps']) ||
        (reps.high == null && reps.low != null && _isInt(reps.low!) && _inRange(reps.low, 1, 100));
    if (name == null || weight.high != null || !_inRange(weight.low, 0.25, 2000) || !repsRead) {
      final shown = text ??
          [
            for (final part in [name, _asText(item['weight']), _asText(item['reps'])]) ?part,
          ].join(' ');
      if (shown.isNotEmpty) {
        final noWeight = name != null && !_isPresent(item['weight']);
        notImported.add({'text': shown, 'reason': noWeight ? 'no_weight' : 'unreadable'});
      }
      continue;
    }
    final unit = _normalizeUnit(item['unit']);
    final count = reps.low?.toInt() ?? 1;
    final dateText = _asText(item['dateText']);
    final date = _parsePrDate(dateText, _asText(item['date']));
    // The same PR on two overlapping photos is one PR.
    final key = [normalizeExerciseName(name), weight.low, unit, count, date.date, date.mdy, date.dmy, dateText].join('|');
    if (!seen.add(key)) continue;
    prs.add({
      'name': name,
      'match': ctx.match(name, item['match'], item['confidence']),
      'weight': weight.low,
      'unit': ?unit,
      'reps': count,
      'dateText': ?dateText,
      'note': ?_asText(item['note']),
      'text': ?text,
    });
    dates.add(date);
  }
  for (final item in _asArray(raw['notImported'])) {
    final obj = _asObject(item);
    final text = _asText(obj == null ? item : obj['text']);
    if (text == null) continue;
    final reason = _asText(obj?['reason']);
    notImported.add({'text': text, 'reason': _notImportedReasons.contains(reason) ? reason : 'other'});
  }
  if (prs.isEmpty) return const NormalizeNoWorkout();

  // One date that reads only one way ("3/25/24") settles the others.
  final monthFirst = dates.any((d) => d.mdy != null && d.dmy == null);
  final dayFirst = dates.any((d) => d.dmy != null && d.mdy == null);
  var needsOrder = false;
  for (var i = 0; i < prs.length; i++) {
    final d = dates[i];
    final both = d.mdy != null && d.dmy != null && d.mdy != d.dmy;
    if (both && monthFirst == dayFirst) {
      needsOrder = true;
      prs[i]['dateOptions'] = {'mdy': d.mdy, 'dmy': d.dmy};
      continue;
    }
    final day = d.date ?? (both ? (monthFirst ? d.mdy : d.dmy) : d.mdy ?? d.dmy);
    if (day == null) continue;
    prs[i]['date'] = day;
    if (d.approximate) prs[i]['dateApproximate'] = true;
  }

  return NormalizeOk({
    'schemaVersion': 4,
    'type': 'prs',
    'prCount': prs.length,
    'prs': prs,
    'notImported': notImported,
    'flags': {
      'handwritten': raw['handwritten'] == true,
      'needsUnit': prs.any((p) => p['unit'] == null),
      'needsDateOrder': needsOrder,
      'uncertainExercises': prs.any((p) => p['match'] == null || (p['match'] as Json)['confidence'] == 'low'),
    },
  }, ImportType.prs);
}
