import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/core/ai_task.dart';

/// The server refuses an import that names a model missing from `ai_models`, and the app
/// falls back to its built-in names when it can't load that table.
void main() {
  final migrations = [
    for (final file in Directory('supabase/migrations').listSync().whereType<File>())
      if (file.path.endsWith('.sql')) file.readAsStringSync(),
  ].where((sql) => sql.contains('insert into public.ai_models')).join('\n');

  for (final MapEntry(key: provider, value: tiers) in kCloudModels.entries) {
    for (final name in tiers.values.toSet()) {
      test('$name is added to ai_models by a migration', () {
        expect(migrations, contains("('${provider.id}', '$name',"));
      });
    }
  }

  test('every provider the app has is covered', () {
    expect(kCloudModels.keys, unorderedEquals(CloudAiProvider.values));
  });
}
