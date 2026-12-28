import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../exercises/providers/exercises_provider.dart';
import '../../exercises/widgets/exercise_picker.dart';
import '../models/ai_import_result.dart';

/// Fixes one exercise name: pick one from the catalog, or save it as a new
/// custom exercise (the default for a combination lift like "2 Hang Clean +
/// 1 Jerk", which no catalog entry matches).
class ExerciseFixDialog extends ConsumerStatefulWidget {
  const ExerciseFixDialog({super.key, required this.name});

  /// The exercise as printed in the file.
  final String name;

  @override
  ConsumerState<ExerciseFixDialog> createState() => _ExerciseFixDialogState();
}

class _ExerciseFixDialogState extends ConsumerState<ExerciseFixDialog> {
  late final TextEditingController _custom = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _createCustom() {
    final name = _custom.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, CreateCustomExercise(name));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exercises = ref.watch(exercisesProvider).value ?? const [];
    return AlertDialog(
      title: Text('Fix "${widget.name}"'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Use one of your exercises', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              ExercisePicker(
                key: const Key('ai_import_fix_picker'),
                exercises: exercises,
                selected: null,
                onSelected: (e) => Navigator.pop(context, UseExistingExercise(e)),
                onAddCustom: (name) async => Navigator.pop(context, CreateCustomExercise(name)),
              ),
              const SizedBox(height: 24),
              Text('Or save it as a new custom exercise', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                "A custom exercise isn't linked to any other lift's PRs.",
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('ai_import_fix_custom_name'),
                controller: _custom,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Custom exercise name'),
                onSubmitted: (_) => _createCustom(),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  key: const Key('ai_import_fix_custom'),
                  onPressed: _createCustom,
                  child: const Text('Save as custom'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
