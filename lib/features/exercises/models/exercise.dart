import '../../../core/utils/distance_converter.dart';
import '../../../core/utils/exercise_name.dart';
import '../../../shared/models/set_measure.dart';
import 'exercise_defaults.dart';

class Exercise {
  const Exercise({
    required this.id,
    required this.name,
    required this.isPredefined,
    this.userId,
    this.slug,
    this.aliases = const [],
    this.retiredAt,
    this.createdAt,
    this.defaultMeasure,
    this.defaultScoreMeasure,
    this.defaultLoad,
    this.distanceUnit,
  });

  final String id;
  final String name;
  final bool isPredefined;
  final String? userId;

  /// An official exercise's permanent identity (`clean_and_jerk`), which
  /// survives a database rebuild where [id] doesn't. Null on custom ones.
  final String? slug;

  /// Other names an official exercise answers to ("C&J"). Always empty on
  /// custom ones.
  final List<String> aliases;

  /// Set when an official exercise has been retired: hidden from pickers, but
  /// still valid everywhere it's already used.
  final DateTime? retiredAt;

  /// Breaks ties between same-named rows the way the server does (oldest
  /// first). Null in tests that don't care.
  final DateTime? createdAt;

  /// What a new batch of this exercise's sets is measured in (calories for
  /// an Assault Bike); null means reps.
  final SetMeasure? defaultMeasure;

  /// The score a new batch records ("for time"); null means none.
  final SetMeasure? defaultScoreMeasure;

  /// `'weighted'`, `'bodyweight'` or `'none'`; null means weighted. A
  /// bodyweight or no-load exercise's sets start with no load.
  final String? defaultLoad;

  /// The distance unit this exercise always shows in (ergs read in meters),
  /// or null to follow the lifter's.
  final DistanceUnit? distanceUnit;

  /// The four defaults as one value.
  ExerciseDefaults get defaults => ExerciseDefaults(
        measure: defaultMeasure,
        score: defaultScoreMeasure,
        load: defaultLoad,
        distanceUnit: distanceUnit,
      );

  /// Whether a new batch starts with no load.
  bool get startsWithoutLoad => defaultLoad == 'none' || defaultLoad == 'bodyweight';

  bool get isRetired => retiredAt != null;

  /// Every normalized name this exercise answers to: its name plus aliases.
  Iterable<String> get matchKeys sync* {
    yield normalizeExerciseName(name);
    for (final a in aliases) {
      yield normalizeExerciseName(a);
    }
  }

  factory Exercise.fromJson(Map<String, dynamic> json) => Exercise(
        id: json['id'] as String,
        name: json['name'] as String,
        isPredefined: json['is_predefined'] as bool,
        userId: json['user_id'] as String?,
        slug: json['slug'] as String?,
        aliases: [for (final a in (json['aliases'] as List?) ?? const []) a as String],
        retiredAt: json['retired_at'] == null ? null : DateTime.parse(json['retired_at'] as String),
        createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
        defaultMeasure: SetMeasure.tryFromDb(json['default_measure']),
        defaultScoreMeasure: SetMeasure.tryFromDb(json['default_score_measure']),
        defaultLoad: json['default_load'] as String?,
        distanceUnit: DistanceUnit.tryFromDb(json['distance_unit']),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Exercise && other.id == id);

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => name;
}
