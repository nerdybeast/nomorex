import 'program_day.dart';
import 'program_week.dart';

/// A reusable, multi-week training template a user authors once and can
/// "start" repeatedly (see `ProgramInstance`) — authoring-time data. A
/// `Workout` is still the only runtime/logged entity.
class Program {
  const Program({
    required this.id,
    required this.userId,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.description,
    this.isPublic = false,
    this.isArchived = false,
    this.archivedAt,
    this.weeks = const [],
    this.ownerDisplayName,
    this.isCopy = false,
    this.isImported = false,
    this.copiedFromUserId,
    this.copiedFromDisplayName,
    this.copiedFromProgramId,
  });

  final String id;
  final String userId;

  /// Author's `profiles.display_name`, present only when the query embedded
  /// `profiles(display_name)`. Render it through `ownerDisplayName()` in
  /// core/utils/owner_name.dart — null means "no name to show", not "no owner".
  final String? ownerDisplayName;
  final String name;
  final String? description;
  final bool isPublic;
  final bool isArchived;
  final DateTime? archivedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ProgramWeek> weeks;

  /// The [ProgramDay.dayOffset] of the program's last scheduled day, or null
  /// when it has no days.
  int? get lastDayOffset {
    int? last;
    for (final w in weeks) {
      for (final d in w.days) {
        if (last == null || d.dayOffset > last) last = d.dayOffset;
      }
    }
    return last;
  }

  /// A saved copy of another user's public program. Permanent and never
  /// public; see `Workout.isCopy`.
  final bool isCopy;

  /// Created by AI import; see `Workout.isImported`.
  final bool isImported;
  final String? copiedFromUserId;

  /// The author's display name, snapshotted when the copy was made.
  final String? copiedFromDisplayName;
  final String? copiedFromProgramId;

  Program withWeeks(List<ProgramWeek> weeks) => Program(
        id: id,
        userId: userId,
        name: name,
        createdAt: createdAt,
        updatedAt: updatedAt,
        description: description,
        isPublic: isPublic,
        isArchived: isArchived,
        archivedAt: archivedAt,
        weeks: weeks,
        ownerDisplayName: ownerDisplayName,
        isCopy: isCopy,
        isImported: isImported,
        copiedFromUserId: copiedFromUserId,
        copiedFromDisplayName: copiedFromDisplayName,
        copiedFromProgramId: copiedFromProgramId,
      );

  /// This program with one day re-read from its row. The day keeps its place
  /// in the schedule ([ProgramDay.dayOffset]), which the row doesn't hold.
  Program withDayFromJson(Map<String, dynamic> row) => withWeeks([
        for (final w in weeks)
          w.withDays([for (final d in w.days) d.id == row['id'] ? ProgramDay.fromJson(row, dayOffset: d.dayOffset) : d]),
      ]);

  /// This program with a week's label and notes replaced; empty clears them.
  Program withWeekText(String weekId, {String? label, String? notes}) => withWeeks([
        for (final w in weeks)
          w.id != weekId
              ? w
              : ProgramWeek(
                  id: w.id,
                  programId: w.programId,
                  weekNumber: w.weekNumber,
                  position: w.position,
                  label: label == null || label.isEmpty ? null : label,
                  notes: notes == null || notes.isEmpty ? null : notes,
                  days: w.days,
                ),
      ]);

  factory Program.fromJson(Map<String, dynamic> json) {
    final rawWeeks = sortedWeekJson(json['program_weeks'] as List?);
    final weeks = [
      for (var i = 0; i < rawWeeks.length; i++) ProgramWeek.fromJson(rawWeeks[i], weekIndex: i),
    ];
    return Program(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      isPublic: (json['is_public'] as bool?) ?? false,
      isArchived: (json['is_archived'] as bool?) ?? false,
      archivedAt: json['archived_at'] != null
          ? DateTime.parse(json['archived_at'] as String)
          : null,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      weeks: weeks,
      ownerDisplayName: (json['profiles'] as Map<String, dynamic>?)?['display_name'] as String?,
      isCopy: (json['is_copy'] as bool?) ?? false,
      isImported: (json['is_imported'] as bool?) ?? false,
      copiedFromUserId: json['copied_from_user_id'] as String?,
      copiedFromDisplayName: json['copied_from_display_name'] as String?,
      copiedFromProgramId: json['copied_from_program_id'] as String?,
    );
  }
}

/// A program's weeks as PostgREST returned them, in program order: by
/// `position`, then `week_number`, the same order `start_program` dates them in.
List<Map<String, dynamic>> sortedWeekJson(List? raw) =>
    (raw ?? const []).cast<Map<String, dynamic>>().toList()
      ..sort((a, b) {
        final byPosition = (a['position'] as int).compareTo(b['position'] as int);
        return byPosition != 0
            ? byPosition
            : ((a['week_number'] as int?) ?? 0).compareTo((b['week_number'] as int?) ?? 0);
      });
