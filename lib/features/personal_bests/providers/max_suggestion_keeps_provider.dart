import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'max_suggestion_keeps_provider.g.dart';

/// When the lifter last answered "Keep" to a suggested current max, by
/// exercise id (#234). A suggestion then waits for sets logged after that,
/// so it isn't asked again until new evidence arrives.
///
/// Saved on the device: it only quiets a prompt, and losing it just asks
/// once more. If the device can't store it (or in widget tests, where there's
/// no platform plugin), nothing is remembered past this session.
@Riverpod(keepAlive: true)
class MaxSuggestionKeepsNotifier extends _$MaxSuggestionKeepsNotifier {
  static const _key = 'max_suggestion_kept';

  @override
  Future<Map<String, DateTime>> build() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return {};
      return {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries) e.key: ?DateTime.tryParse(e.value as String),
      };
    } catch (_) {
      return {};
    }
  }

  /// Keeps the current max for [exerciseId] over evidence up to [at].
  Future<void> keep(String exerciseId, DateTime at) async => _write({...await _current(), exerciseId: at});

  /// Takes back a [keep] (its Undo).
  Future<void> undo(String exerciseId, DateTime? previous) async {
    final next = {...await _current()};
    if (previous == null) {
      next.remove(exerciseId);
    } else {
      next[exerciseId] = previous;
    }
    await _write(next);
  }

  Future<Map<String, DateTime>> _current() async {
    try {
      return await future;
    } catch (_) {
      return {};
    }
  }

  Future<void> _write(Map<String, DateTime> next) async {
    state = AsyncData(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode({for (final e in next.entries) e.key: e.value.toIso8601String()}));
    } catch (_) {
      // Not saved; it still applies for this session.
    }
  }
}
