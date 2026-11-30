import 'package:material_ui/material_ui.dart';

import '../../community/models/community_tab_request.dart';

/// A Training view's search field, with a clear button once there's text.
class TrainingSearchField extends StatelessWidget {
  const TrainingSearchField({
    super.key,
    required this.keyPrefix,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final String keyPrefix;
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: Key('${keyPrefix}_search'),
      controller: controller,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                key: Key('${keyPrefix}_search_clear'),
                icon: const Icon(Icons.close),
                tooltip: 'Clear search',
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        isDense: true,
      ),
      onChanged: onChanged,
    );
  }
}

/// A search that matched nothing: names what was searched for and offers to
/// clear it. With [community], it also offers to look there, since the lifter
/// has just learned they don't have it.
class NoSearchResults extends StatelessWidget {
  const NoSearchResults({
    super.key,
    required this.keyPrefix,
    required this.message,
    required this.onClear,
    this.community,
  });

  final String keyPrefix;
  final String message;
  final VoidCallback onClear;
  final CommunityTab? community;

  @override
  Widget build(BuildContext context) {
    final tab = community;
    return Center(
      // Scrolls when the keyboard leaves it little room.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            TextButton(
              key: Key('${keyPrefix}_no_results_clear'),
              onPressed: onClear,
              child: const Text('Clear search'),
            ),
            if (tab != null)
              TextButton(
                key: Key('${keyPrefix}_no_results_community'),
                onPressed: () => openCommunity(context, tab),
                child: const Text('Find in Community'),
              ),
          ],
        ),
      ),
    );
  }
}
