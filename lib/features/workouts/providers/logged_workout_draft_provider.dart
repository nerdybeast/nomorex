import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../utils/logged_time.dart';

part 'logged_workout_draft_provider.g.dart';

/// What the lifter has said about a finished workout they're logging (#268)
/// that isn't in the database yet: everything except its exercises and sets.
class LoggedWorkoutDraft {
  const LoggedWorkoutDraft({this.efforts = const {}, this.time, this.title, this.notes, this.sessionNotes});

  /// How hard the last set of a batch was, as RPE by set id.
  final Map<String, double> efforts;

  /// Null until the save page works out the default.
  final LoggedTime? time;

  /// Null while untouched, so the workout's own name and description show.
  final String? title;
  final String? notes;
  final String? sessionNotes;

  LoggedWorkoutDraft copyWith({
    Map<String, double>? efforts,
    LoggedTime? time,
    String? title,
    String? notes,
    String? sessionNotes,
  }) => LoggedWorkoutDraft(
    efforts: efforts ?? this.efforts,
    time: time ?? this.time,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    sessionNotes: sessionNotes ?? this.sessionNotes,
  );
}

/// The draft of one workout, kept while its log or save screen is open. It
/// goes when the lifter leaves, on purpose: an effort answer that outlived the
/// flow would show up as a result if the workout were started normally later.
@riverpod
class LoggedWorkoutDraftNotifier extends _$LoggedWorkoutDraftNotifier {
  @override
  LoggedWorkoutDraft build(String workoutId) => const LoggedWorkoutDraft();

  /// Forgets the efforts of [replaced] sets (their rows are gone) and puts
  /// [rpe] on [lastSetId], the last of the sets that took their place.
  void setEffort({Iterable<String> replaced = const [], String? lastSetId, double? rpe}) {
    final efforts = {...state.efforts}..removeWhere((id, _) => replaced.contains(id));
    if (lastSetId != null && rpe != null) efforts[lastSetId] = rpe;
    state = state.copyWith(efforts: efforts);
  }

  void setTime(LoggedTime time) => state = state.copyWith(time: time);

  void setText({String? title, String? notes, String? sessionNotes}) =>
      state = state.copyWith(title: title, notes: notes, sessionNotes: sessionNotes);
}
