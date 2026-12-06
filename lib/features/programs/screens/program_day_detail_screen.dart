import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/percent_range.dart';
import '../../../core/utils/rpe.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/widgets/set_type_header.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/set_pr_link.dart';
import '../../profile/providers/profile_provider.dart';
import '../../workouts/utils/set_target.dart';
import '../../workouts/providers/one_rep_max_provider.dart';
import '../../workouts/utils/set_resolver.dart';
import '../models/program_day.dart';
import '../models/program_exercise.dart';
import '../models/program_set.dart';
import '../providers/program_detail_provider.dart';
import '../utils/program_day_brief.dart';
import '../../shell/widgets/breadcrumb_title.dart';
import '../../../shared/widgets/load_failure.dart';

/// Read-only preview of a single program day, reached by tapping a day on a
/// program (yours or a Community one) — once a program runs, the same tap
/// opens the real logged workout instead. Reuses the cached
/// [programDetailProvider] rather than issuing a new query.
///
/// Laid out as a session brief: the day's shape first (lifts, sets, peak
/// intensity), then the main lift at full size with its loads resolved from
/// the viewer's own 1RM, then the rest in order.
class ProgramDayDetailScreen extends ConsumerWidget {
  const ProgramDayDetailScreen({super.key, required this.programId, required this.dayId});

  final String programId;
  final String dayId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(programDetailProvider(programId));
    final loads = _Loads(
      byId: ref.watch(oneRepMaxProvider).asData?.value ?? const {},
      byName: ref.watch(oneRepMaxByNameProvider).asData?.value ?? const {},
      unit: ref.watch(unitPreferenceProvider),
      distanceUnit: ref.watch(distanceUnitProvider),
    );

    return Scaffold(
      appBar: AppBar(
        // The program's name for context; the day itself leads the page.
        title: BreadcrumbTitle(title: detail.asData?.value.name ?? ''),
      ),
      body: detail.whenLoaded(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => LoadFailureView(
          title: "Couldn't load this day",
          retryKey: const Key('program_day_retry'),
          retrying: detail.retrying,
          onRetry: () => ref.invalidate(programDetailProvider(programId)),
        ),
        data: (program) {
          final week = program.weeks.firstWhere((w) => w.days.any((d) => d.id == dayId));
          final day = week.days.firstWhere((d) => d.id == dayId);
          final theme = Theme.of(context);
          final tokens = NomorexTokens.of(context);
          final exercises = day.exercises;

          return ListView(
            // Narrower than list screens: the brief reads reps to load across a
            // row, which shouldn't stretch across a desktop window.
            padding: contentPadding(context, bottom: 32, maxWidth: 640),
            children: [
              Text(day.title, style: theme.textTheme.headlineMedium),
              const SizedBox(height: 2),
              Text(
                'Week ${week.weekNumber}${week.label != null ? ' · ${week.label}' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3),
              ),
              if (day.notes != null && day.notes!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(day.notes!, style: tokens.bodySmall),
              ],
              const SizedBox(height: 16),
              if (day.isRestDay)
                const _QuietState(title: 'Rest day', message: 'Nothing is programmed. Recover.')
              else if (exercises.isEmpty)
                const _QuietState(title: 'No workout scheduled', message: 'This day has no exercises yet.')
              else ...[
                _DayTiles(day: day, unit: loads.unit),
                const SizedBox(height: 16),
                if (day.hasMultipleSessions)
                  // Each session is its own workout, so each gets its own
                  // heading and list.
                  for (final (i, session) in day.sessions.indexed) ...[
                    if (i > 0) const SizedBox(height: 20),
                    Semantics(
                      header: true,
                      child: Text(session.label(i).toUpperCase(), style: tokens.eyebrow),
                    ),
                    if (session.notes?.trim() case final notes? when notes.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(notes, style: tokens.bodySmall),
                    ],
                    const SizedBox(height: 8),
                    if (session.exercises.isEmpty)
                      Text('No exercises yet.', style: tokens.bodySmall.copyWith(color: tokens.fg3))
                    else
                      _Lifts(key: ValueKey(session.id), exercises: session.exercises, loads: loads),
                  ]
                else
                  // Keyed by day so a different day starts from its own first lift.
                  _Lifts(key: ValueKey(day.id), exercises: exercises, loads: loads),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The viewer's 1RMs and unit, and how a set resolves against them. Sets on
/// someone else's public program carry *their* exercise ids, so lookups fall
/// back to the lift's name (see [lookupOneRepMax]).
class _Loads {
  const _Loads({required this.byId, required this.byName, required this.unit, required this.distanceUnit});

  final Map<String, OneRepMax> byId;
  final Map<String, OneRepMax> byName;
  final String unit;

  /// The lifter's distance unit; [distanceUnitOf] applies an exercise's own.
  final DistanceUnit distanceUnit;

  /// The unit [ex]'s distances show in: its own when the catalog pins one.
  DistanceUnit distanceUnitOf(ProgramExercise ex) => distanceUnitFor(ex.distanceUnit, distanceUnit);

  String basisId(ProgramSet set, ProgramExercise ex) => set.basisExerciseId ?? ex.exerciseId;

  String basisName(ProgramSet set, ProgramExercise ex) =>
      set.basisExerciseId != null ? (set.basisExerciseName ?? ex.exerciseName) : ex.exerciseName;

  OneRepMax? oneRepMax(ProgramSet set, ProgramExercise ex) => lookupOneRepMax(
        basisExerciseId: basisId(set, ex),
        basisExerciseName: basisName(set, ex),
        byExerciseId: byId,
        byExerciseName: byName,
      );

  ({double low, double? high})? resolve(ProgramSet set, ProgramExercise ex) => resolveSetWeightRangeKg(
        weightMode: set.weightMode,
        percentage: set.percentage,
        percentageMax: set.percentageMax,
        absoluteWeightKg: set.absoluteWeightKg,
        oneRepMaxKg: oneRepMax(set, ex)?.kg,
      );
}

/// What a lift asks for overall: its load range across every set it can
/// resolve, whether any of that rests on an estimated 1RM, and whether some
/// percentage set has no 1RM to resolve against.
class _LiftLoad {
  _LiftLoad(ProgramExercise ex, _Loads loads) : noLoadOnly = ex.sets.isNotEmpty && ex.sets.every((s) => isNoLoad(s.weightMode)) {
    for (final set in ex.sets) {
      if (isOpenLoad(set.weightMode)) {
        hasOpen = true;
        continue;
      }
      final r = loads.resolve(set, ex);
      if (r == null) {
        if (set.weightMode == 'percentage') missingBasis ??= set;
        continue;
      }
      final top = r.high ?? r.low;
      low = low == null || r.low < low! ? r.low : low;
      high = high == null || top > high! ? top : high;
      if (set.weightMode == 'percentage' && (loads.oneRepMax(set, ex)?.isEstimated ?? false)) estimated = true;
    }
  }

  double? low;
  double? high;
  bool estimated = false;
  bool hasOpen = false;

  /// Every set has no load at all (an Assault Bike): there's no load to
  /// show, not even "choose load".
  final bool noLoadOnly;

  /// The first percentage set with no 1RM behind it: what Set PR points at.
  ProgramSet? missingBasis;

  bool get resolved => low != null;
}

class _DayTiles extends StatelessWidget {
  const _DayTiles({required this.day, required this.unit});

  final ProgramDay day;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final peakPct = peakPercentage(day);
    final peakKg = peakAbsoluteKg(day);
    return Row(
      children: [
        Expanded(child: _Tile(value: '${day.exercises.length}', label: day.exercises.length == 1 ? 'lift' : 'lifts')),
        const SizedBox(width: 8),
        Expanded(child: _Tile(value: '${totalSets(day)}', label: totalSets(day) == 1 ? 'set' : 'sets')),
        if (peakPct != null || peakKg != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: peakPct != null
                ? _Tile(value: formatPercentTarget(peakPct, null), label: 'peak intensity', hot: true)
                : _Tile(value: formatWeightForPreference(peakKg!, unit), label: 'top load', hot: true),
          ),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.value, required this.label, this.hot = false});

  final String value;
  final String label;

  /// The day's peak: the one number set in orange.
  final bool hot;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.bg1,
        border: Border.all(color: palette.borderSubtle),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: tokens.stat.copyWith(color: hot ? palette.primaryText : palette.fg1)),
          ),
          Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens.fg3)),
        ],
      ),
    );
  }
}

/// The day's lifts in order. The first opens expanded; tapping any other
/// expands it in place, and tapping an open lift's header folds it back into
/// a row. Several can be open at once. Runs of folded lifts share one
/// [ListGroup] between the open cards.
class _Lifts extends StatefulWidget {
  const _Lifts({super.key, required this.exercises, required this.loads});

  final List<ProgramExercise> exercises;
  final _Loads loads;

  @override
  State<_Lifts> createState() => _LiftsState();
}

class _LiftsState extends State<_Lifts> {
  late final Set<String> _open = {widget.exercises.first.id};

  void _toggle(String id) => setState(() => _open.contains(id) ? _open.remove(id) : _open.add(id));

  @override
  Widget build(BuildContext context) {
    final exercises = widget.exercises;
    final loads = widget.loads;
    // Set PR links an open card already shows; folded rows don't repeat them.
    final linked = {
      for (final e in exercises)
        if (_open.contains(e.id)) ?_missingBasisId(e, loads),
    };

    final children = <Widget>[];
    var folded = <Widget>[];
    void flushFolded() {
      if (folded.isEmpty) return;
      children.add(ListGroup(children: folded));
      folded = <Widget>[];
    }

    for (var i = 0; i < exercises.length; i++) {
      final e = exercises[i];
      if (_open.contains(e.id)) {
        flushFolded();
        children.add(_LiftCard(index: i + 1, exercise: e, loads: loads, onCollapse: () => _toggle(e.id)));
      } else {
        folded.add(
          _LiftRow(index: i + 1, exercise: e, loads: loads, linkedBasisIds: linked, onExpand: () => _toggle(e.id)),
        );
      }
    }
    flushFolded();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          children[i],
        ],
      ],
    );
  }
}

/// An expanded lift at full size: orange index and edge, its load range large
/// in blue mono, and its set groups as rows. The header folds it back.
class _LiftCard extends StatelessWidget {
  const _LiftCard({required this.index, required this.exercise, required this.loads, required this.onCollapse});

  final int index;
  final ProgramExercise exercise;
  final _Loads loads;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final load = _LiftLoad(exercise, loads);
    final groups = groupConsecutiveSets(exercise.sets);
    final percentages = exercise.sets.where((s) => s.weightMode == 'percentage').toList();
    final basisSet = percentages.isEmpty ? null : percentages.first;
    final basisMax = basisSet == null ? null : loads.oneRepMax(basisSet, exercise);

    final pctRange = basisSet == null ? null : formatPercentTarget(_minPct(percentages), _maxPctOrNull(percentages));

    // Its own semantics container, so the card's loads are read with the card
    // rather than merged into the page around it.
    return Semantics(
      container: true,
      child: Container(
        key: ValueKey('program_day_lift_card_${exercise.id}'),
        decoration: BoxDecoration(
          color: palette.bg1,
          border: Border.all(color: palette.primaryBorder),
          borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
        ),
        // The border insets the child by its 1px width, so the band is clipped
        // to the border's inner curve; clipping to the outer radius let its
        // corners poke past the border.
        child: ClipRRect(
          borderRadius: BorderRadius.circular(NomorexSizes.radiusLg - 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The warmth sits in a header band behind the name, as a row tint
              // (like today's day row), not as a fill for the whole card.
              Semantics(
                container: true,
                expanded: true,
                onTapHint: 'Collapse',
                child: Material(
                  color: Color.alphaBlend(palette.primarySubtle, palette.bg1),
                  child: InkWell(
                    key: ValueKey('program_day_lift_header_${exercise.id}'),
                    onTap: onCollapse,
                    hoverColor: palette.primarySubtle,
                    highlightColor: palette.primarySubtle,
                    splashColor: Colors.transparent,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text('$index', style: _indexStyle(context, palette.primaryText)),
                              const SizedBox(width: 8),
                              Expanded(child: Text(exercise.exerciseName, style: theme.textTheme.titleLarge)),
                              const SizedBox(width: 8),
                              Icon(Icons.expand_less, size: 20, color: tokens.fg3),
                            ],
                          ),
                          if (exercise.notes != null && exercise.notes!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(exercise.notes!, style: tokens.bodySmall),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: _HeadlineLoad(exercise: exercise, load: load, loads: loads, pctRange: pctRange),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          [
                            _setsSummary(groups, loads.distanceUnitOf(exercise)),
                            // With no 1RM the percentage is the headline, so it
                            // isn't repeated here.
                            if (pctRange != null && load.resolved)
                              '$pctRange'
                                  '${basisMax == null ? '' : ' of ${formatWeightForPreference(basisMax.kg, loads.unit)} ${basisMax.isEstimated ? 'est. 1RM' : 'PR'}'}',
                          ].join('\n'),
                          textAlign: TextAlign.right,
                          style: tokens.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...withSetTypeHeaders(
                      groups,
                      typeOf: (g) => g.first.setType,
                      header: (type) => SetTypeHeader(type: type, padding: const EdgeInsets.only(top: 10, bottom: 2)),
                      row: (g) => _GroupRow(group: g, exercise: exercise, loads: loads),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The main lift's load, as big as the page sets anything: the resolved
/// range in blue mono, or what stands in for it when nothing resolves.
class _HeadlineLoad extends StatelessWidget {
  const _HeadlineLoad({required this.exercise, required this.load, required this.loads, required this.pctRange});

  final ProgramExercise exercise;
  final _LiftLoad load;
  final _Loads loads;

  /// The lift's %1RM range ("70–75%"), the headline when no 1RM resolves it.
  final String? pctRange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final big = tokens.weightLg.copyWith(fontSize: 28, height: 32 / 28, letterSpacing: -0.4);
    final unitStyle = theme.textTheme.bodyMedium?.copyWith(color: tokens.fg2);
    final low = load.low;
    if (low != null) {
      final text = formatWeightRangeForPreference(low, load.high == low ? null : load.high, loads.unit);
      // The number carries the weight; the unit steps down beside it. "Both"
      // reads "220 lbs / 100 kg", which has no single unit to split off.
      final suffix = ' ${loads.unit}';
      final split = loads.unit != 'both' && text.endsWith(suffix);
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: split ? text.substring(0, text.length - suffix.length) : text,
              style: big.copyWith(color: palette.info),
            ),
            if (split) TextSpan(text: suffix, style: unitStyle),
            if (load.estimated) TextSpan(text: ' (est.)', style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3)),
          ],
        ),
        key: const Key('program_day_main_load'),
      );
    }
    final missing = load.missingBasis;
    if (missing != null) {
      // No 1RM: the prescription itself stays the focal figure, with the
      // way to resolve it right under it.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pctRange != null)
            Text(
              pctRange!,
              key: const Key('program_day_main_pct'),
              style: tokens.stat.copyWith(fontSize: 28, height: 32 / 28, letterSpacing: -0.4),
            ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('No 1RM yet · ', style: tokens.bodySmall),
              _setPrLink(missing, exercise, loads, tokens.bodySmall),
            ],
          ),
        ],
      );
    }
    if (load.noLoadOnly) return const SizedBox.shrink();
    return Text(kOpenLoadLabel, style: theme.textTheme.titleLarge?.copyWith(color: tokens.fg3));
  }
}

/// One group of identical sets: "3 × 3", what it's measured against, and
/// the load, right-aligned so loads line up down the lift.
class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group, required this.exercise, required this.loads});

  final SetGroup group;
  final ProgramExercise exercise;
  final _Loads loads;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final set = group.first;
    final isPct = set.weightMode == 'percentage';
    final middle = [
      ?set.scoreMeasure?.scoreLabel,
      if (isPct)
        '${formatPercentTarget(set.percentage, set.percentageMax)}'
            '${set.basisExerciseId != null ? ' ${loads.basisName(set, exercise)}' : ''}',
      ?formatRpeTarget(set.rpeMin, set.rpeMax),
    ].join(' · ');

    Widget value;
    if (isNoLoad(set.weightMode)) {
      value = const SizedBox.shrink();
    } else if (isOpenLoad(set.weightMode)) {
      value = Text(kOpenLoadLabel, style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3));
    } else {
      final r = loads.resolve(set, exercise);
      if (r == null) {
        // No 1RM to resolve against: the lift's headline (or its row) carries
        // the one Set PR link, so the set rows don't repeat it.
        value = const SizedBox.shrink();
      } else {
        final estimated = isPct && (loads.oneRepMax(set, exercise)?.isEstimated ?? false);
        value = Text(
          formatResolvedWeightRange(r.low, r.high, loads.unit, estimated: estimated),
          textAlign: TextAlign.right,
          style: tokens.weight.copyWith(color: isPct ? palette.info : palette.fg1),
        );
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.borderSubtle)),
      ),
      child: Row(
        children: [
          // "3 × 3" fits 64; "3 × 500–600 m" needs more.
          SizedBox(
            width: set.measure.isReps ? 64 : 120,
            child: Text(setGroupLabel(group, distanceUnit: loads.distanceUnitOf(exercise)), style: theme.textTheme.bodyMedium),
          ),
          Expanded(
            child: Text(middle, style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3)),
          ),
          const SizedBox(width: 8),
          value,
        ],
      ),
    );
  }
}

/// A folded lift: its order, name, a one-line summary ("4 × 3 · 50–70% of
/// Snatch") and its load range on the right, as a coach's sheet collapses
/// it. Tapping it expands it into a [_LiftCard].
class _LiftRow extends StatelessWidget {
  const _LiftRow({
    required this.index,
    required this.exercise,
    required this.loads,
    required this.onExpand,
    this.linkedBasisIds = const {},
  });

  final int index;
  final ProgramExercise exercise;
  final _Loads loads;
  final VoidCallback onExpand;

  /// Basis lifts whose Set PR link an open card already shows; this row
  /// doesn't repeat them.
  final Set<String> linkedBasisIds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final groups = groupConsecutiveSets(exercise.sets);
    final load = _LiftLoad(exercise, loads);
    final pct = exercise.sets.where((s) => s.weightMode == 'percentage').toList();
    final allPct = pct.isNotEmpty && pct.length == exercise.sets.length;
    final basisIds = pct.map((s) => s.basisExerciseId).toSet();
    final first = exercise.sets.isEmpty ? null : exercise.sets.first;
    final rpe = first == null ? null : formatRpeTarget(first.rpeMin, first.rpeMax);
    final summary = [
      _setsSummary(groups, loads.distanceUnitOf(exercise)),
      if (allPct && basisIds.length == 1)
        '${formatPercentTarget(_minPct(pct), _maxPctOrNull(pct))}'
            '${first!.basisExerciseId != null ? ' of ${loads.basisName(first, exercise)}' : ''}',
      if (groups.length == 1 && rpe != null) rpe,
    ].join(' · ');

    Widget value;
    final low = load.low;
    final missing = load.missingBasis;
    if (low != null) {
      value = Text(
        formatResolvedWeightRange(low, load.high == low ? null : load.high, loads.unit, estimated: load.estimated),
        textAlign: TextAlign.right,
        style: tokens.weight.copyWith(color: pct.isNotEmpty ? palette.info : palette.fg1),
      );
    } else if (missing != null && !linkedBasisIds.contains(loads.basisId(missing, exercise))) {
      value = _setPrLink(missing, exercise, loads, tokens.bodySmall);
    } else if (missing != null) {
      // The hero already links this PR; say why there's no load instead of
      // leaving the column blank or linking it twice.
      value = Text(
        'needs ${loads.basisName(missing, exercise)} PR',
        style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3),
      );
    } else if (load.noLoadOnly) {
      value = const SizedBox.shrink();
    } else {
      value = Text(kOpenLoadLabel, style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3));
    }

    // An explicit button, so a row that also holds a Set PR link is still
    // announced as something that expands rather than as a plain group.
    return Semantics(
      container: true,
      button: true,
      expanded: false,
      onTapHint: 'Expand',
      child: GroupableTile(
        key: ValueKey('program_day_lift_row_${exercise.id}'),
        onTap: onExpand,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 24, child: Text('$index', style: _indexStyle(context, tokens.fg3))),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(exercise.exerciseName, style: theme.textTheme.titleSmall),
                  Text(summary, style: tokens.bodySmall),
                  if (exercise.notes != null && exercise.notes!.isNotEmpty)
                    Text(
                      exercise.notes!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: tokens.fg3),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            value,
            const SizedBox(width: 4),
            Icon(Icons.expand_more, size: 20, color: tokens.fg3),
          ],
        ),
      ),
    );
  }
}

/// A lift's order number: Inter with tabular figures (mono is for loads).
TextStyle? _indexStyle(BuildContext context, Color color) => Theme.of(context)
    .textTheme
    .labelMedium
    ?.copyWith(color: color, height: 20 / 12, fontFeatures: const [FontFeature.tabularFigures()]);

/// The id of the main lift's basis when the page offers its Set PR link.
String? _missingBasisId(ProgramExercise main, _Loads loads) {
  final load = _LiftLoad(main, loads);
  final missing = load.missingBasis;
  return load.resolved || missing == null ? null : loads.basisId(missing, main);
}

/// Set PR for a set's basis lift, naming that lift when it isn't the one on
/// the row ("set Snatch PR" beside Snatch Pull), so it's clear whose PR it is.
Widget _setPrLink(ProgramSet set, ProgramExercise exercise, _Loads loads, TextStyle? style) {
  final name = loads.basisName(set, exercise);
  final other = set.basisExerciseId != null && name.toLowerCase() != exercise.exerciseName.toLowerCase();
  return SetPrLink(
    exerciseId: loads.basisId(set, exercise),
    exerciseName: name,
    style: style,
    label: other ? 'set $name PR' : 'set PR',
  );
}

/// "6 × 3" (or "5 × 15 cal") when every set asks for the same, "4 sets"
/// when they don't. [distanceUnit] is the one the exercise shows in.
String _setsSummary(List<SetGroup> groups, DistanceUnit distanceUnit) {
  final all = [for (final g in groups) ...g.sets];
  if (all.isEmpty) return 'No sets';
  String target(ProgramSet s) => setTarget(
        measure: s.measure,
        targetReps: s.targetReps,
        targetRepsMax: s.targetRepsMax,
        targetAmount: s.targetAmount,
        targetAmountMax: s.targetAmountMax,
        distanceUnit: s.distanceUnit ?? distanceUnit,
      );
  final first = target(all.first);
  final uniform = all.every((s) => s.measure == all.first.measure && target(s) == first);
  return uniform ? '${all.length} × $first' : '${all.length} sets';
}

double? _minPct(List<ProgramSet> sets) {
  double? m;
  for (final s in sets) {
    final p = s.percentage;
    if (p != null && (m == null || p < m)) m = p;
  }
  return m;
}

double? _maxPctOrNull(List<ProgramSet> sets) {
  double? m;
  for (final s in sets) {
    final p = s.percentageMax ?? s.percentage;
    if (p != null && (m == null || p > m)) m = p;
  }
  return m == _minPct(sets) ? null : m;
}

class _QuietState extends StatelessWidget {
  const _QuietState({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.bg1,
        border: Border.all(color: palette.borderSubtle),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(message, style: NomorexTokens.of(context).bodySmall),
        ],
      ),
    );
  }
}
