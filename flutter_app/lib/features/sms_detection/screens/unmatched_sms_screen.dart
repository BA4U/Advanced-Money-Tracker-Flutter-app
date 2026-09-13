import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/detected_sms_transaction.dart';
import '../providers/sms_detection_providers.dart';
import '../utils/bank_name_helper.dart';
import '../widgets/teach_pattern_sheet.dart';

/// Messages that looked transaction-shaped (currency symbol + a debit/
/// credit-style keyword) but didn't match any known format closely enough
/// to auto-add — previously these were silently dropped with no record at
/// all. Lets the user turn one into a real transaction and teach the parser
/// that format for next time, in one step.
class UnmatchedSmsScreen extends ConsumerWidget {
  const UnmatchedSmsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unmatchedAsync = ref.watch(unmatchedSmsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Unrecognized messages')),
      body: unmatchedAsync.when(
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.search_off,
                      size: 64,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant
                          .withAlpha(100)),
                  const SizedBox(height: 16),
                  Text('Nothing unrecognized',
                      style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 8),
                  Text(
                    'Messages we couldn\'t match to a known format\nwill show up here so you can teach us the format.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color:
                            Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            itemCount: items.length,
            itemBuilder: (context, index) =>
                _UnmatchedTile(item: items[index]),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _UnmatchedTile extends ConsumerStatefulWidget {
  final DetectedSmsTransaction item;

  const _UnmatchedTile({required this.item});

  @override
  ConsumerState<_UnmatchedTile> createState() => _UnmatchedTileState();
}

class _UnmatchedTileState extends ConsumerState<_UnmatchedTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = widget.item.smsSnippet;
    final isLong = body.length > 120;
    final displayText = _expanded || !isLong ? body : '${body.substring(0, 120)}...';

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(prettyBankName(widget.item.sender),
                style: theme.textTheme.labelMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            GestureDetector(
              onTap: isLong ? () => setState(() => _expanded = !_expanded) : null,
              child: Text(displayText, style: theme.textTheme.bodySmall),
            ),
            if (isLong)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: GestureDetector(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Text(
                    _expanded ? 'Show less' : 'Show full message',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () async {
                    await ref
                        .read(smsDetectionRepositoryProvider)
                        .dismissUnmatched(widget.item.id);
                    ref.invalidate(unmatchedSmsProvider);
                    ref.invalidate(unmatchedSmsCountProvider);
                  },
                  child: const Text('Dismiss'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (context) => TeachPatternSheet(source: widget.item),
                  ),
                  child: const Text('Teach app this format'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
