import '../../workouts/utils/parsed_set.dart';

/// One percentage-mode set staged for insert by the "Add sets" sheet (%1RM),
/// before `ProgramDetailNotifier.addPercentageSets` writes it. The same
/// batch the workout editor writes: a program set has the same prescription
/// columns.
typedef ParsedProgramSet = ParsedSet;
