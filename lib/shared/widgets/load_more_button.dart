import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_theme.dart';

/// What a search over a partly loaded list says: it only covers what's
/// loaded, so it doesn't imply the matches shown are everything.
String loadedOnlyNote(int count, String noun) =>
    'Searching the newest $count $noun. Load more to search older ones.';

/// The foot of a list loaded a page at a time, while more pages exist.
class LoadMoreButton extends StatefulWidget {
  const LoadMoreButton({super.key, required this.onLoadMore, this.searchNote});

  final Future<void> Function() onLoadMore;

  /// Shown above the button while searching ([loadedOnlyNote]).
  final String? searchNote;

  @override
  State<LoadMoreButton> createState() => _LoadMoreButtonState();
}

class _LoadMoreButtonState extends State<LoadMoreButton> {
  bool _busy = false;

  Future<void> _load() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await widget.onLoadMore();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't load more. Check your connection and try again.")),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        children: [
          if (widget.searchNote case final note?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                note,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens.fg3),
              ),
            ),
          FilledButton(
            style: tokens.secondaryButtonStyle,
            onPressed: _busy ? null : _load,
            child: _busy
                ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Load more'),
          ),
        ],
      ),
    );
  }
}
