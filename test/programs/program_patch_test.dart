import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/programs/models/program.dart';

Map<String, dynamic> _day(String id, String week, int position, {String title = 'Day', List<String> sets = const []}) => {
      'id': id,
      'program_week_id': week,
      'day_number': position + 1,
      'title': title,
      'position': position,
      'is_rest_day': false,
      'program_sessions': [
        {
          'id': '$id-s',
          'program_day_id': id,
          'position': 0,
          'program_exercises': [
            {
              'id': '$id-e',
              'program_day_id': id,
              'program_session_id': '$id-s',
              'exercise_id': 'squat',
              'position': 0,
              'exercises': {'name': 'Back Squat'},
              'program_sets': [
                for (final (i, s) in sets.indexed)
                  {'id': s, 'program_exercise_id': '$id-e', 'position': i, 'weight_mode': 'open', 'target_reps': 5},
              ],
            },
          ],
        },
      ],
    };

Program _program() => Program.fromJson({
      'id': 'p1',
      'user_id': 'u1',
      'name': 'Block',
      'description': 'Six weeks',
      'is_public': true,
      'is_archived': false,
      'is_copy': true,
      'copied_from_display_name': 'Sam',
      'created_at': '2026-12-01T00:00:00Z',
      'updated_at': '2026-12-01T00:00:00Z',
      'program_weeks': [
        {'id': 'w1', 'program_id': 'p1', 'week_number': 1, 'position': 0, 'label': 'Base', 'program_days': [_day('d1', 'w1', 0)]},
        {
          'id': 'w2',
          'program_id': 'p1',
          'week_number': 2,
          'position': 1,
          'program_days': [_day('d2', 'w2', 1), _day('d3', 'w2', 2)],
        },
      ],
    });

void main() {
  test('a re-read day replaces only itself, and keeps its date in the schedule', () {
    final before = _program();
    final after = before.withDayFromJson(_day('d3', 'w2', 2, title: 'Heavy', sets: ['a', 'b']));

    final day = after.weeks[1].days[1];
    expect(day.title, 'Heavy');
    expect(day.exercises.single.sets.map((s) => s.id), ['a', 'b']);
    expect(day.dayOffset, 8);
    expect(after.weeks[1].days[0], same(before.weeks[1].days[0]));
    expect(after.weeks[0].label, 'Base');
    expect(
      (after.name, after.description, after.isPublic, after.isCopy, after.copiedFromDisplayName),
      ('Block', 'Six weeks', true, true, 'Sam'),
    );
  });

  test("a week's text is replaced, and empty clears it", () {
    final named = _program().withWeekText('w2', label: 'Peak', notes: 'Go heavy');
    expect((named.weeks[1].label, named.weeks[1].notes), ('Peak', 'Go heavy'));
    expect(named.weeks[1].days, hasLength(2));
    expect(named.weeks[0].label, 'Base');
    expect(named.withWeekText('w2', label: '', notes: '').weeks[1].label, isNull);
  });
}
