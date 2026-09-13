import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/sms_detection_providers.dart';

class SmsDebugScreen extends ConsumerWidget {
  const SmsDebugScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final smsPermAsync = ref.watch(smsPermissionGrantedProvider);
    final notifListenerAsync = ref.watch(notificationListenerEnabledProvider);
    final batteryExemptAsync = ref.watch(batteryExemptProvider);
    final detectionEnabled = ref.watch(smsDetectionEnabledProvider);
    final pendingAsync = ref.watch(pendingDetectionCountProvider);
    final unmatchedAsync = ref.watch(unmatchedSmsCountProvider);
    final historyAsync = ref.watch(detectionHistoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('SMS Detection — Debug')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SectionCard(
            title: 'Permissions & Status',
            children: [
              _statusRow('SMS Read permission', smsPermAsync),
              _statusRow('Notification listener', notifListenerAsync),
              _statusRow('Battery optimization exempt', batteryExemptAsync),
              _boolRow('Detection enabled', detectionEnabled),
            ],
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: 'Counts',
            children: [
              _futureCountRow('Pending detection count', pendingAsync),
              _futureCountRow('Unmatched (unrecognized)', unmatchedAsync),
              _historyCountRow('History total', historyAsync),
            ],
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: 'Actions',
            children: [
              TextButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh all'),
                onPressed: () {
                  ref.invalidate(smsPermissionGrantedProvider);
                  ref.invalidate(notificationListenerEnabledProvider);
                  ref.invalidate(batteryExemptProvider);
                  ref.invalidate(pendingDetectionCountProvider);
                  ref.invalidate(unmatchedSmsCountProvider);
                  ref.invalidate(detectionHistoryProvider);
                },
              ),
              TextButton.icon(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                label: const Text('Clear processed hash cache', style: TextStyle(color: Colors.red)),
                onPressed: () async {
                  final repo = ref.read(smsDetectionRepositoryProvider);
                  await repo.clearProcessedHashes();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Processed hash cache cleared — messages will be re-scanned')),
                    );
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          _EventLogCard(),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

Widget _statusRow(String label, AsyncValue<bool> value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 8),
        value.when(
          data: (ok) => Icon(ok ? Icons.check_circle : Icons.cancel, color: ok ? Colors.green : Colors.red, size: 20),
          loading: () => const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          error: (_, __) => const Icon(Icons.error_outline, color: Colors.orange, size: 20),
        ),
        const SizedBox(width: 4),
        value.whenOrNull(data: (ok) => Text(ok ? 'Yes' : 'No')) ?? const Text('…'),
      ],
    ),
  );
}

Widget _boolRow(String label, bool value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Icon(value ? Icons.check_circle : Icons.cancel, color: value ? Colors.green : Colors.red, size: 20),
        const SizedBox(width: 4),
        Text(value ? 'Yes' : 'No'),
      ],
    ),
  );
}

class _EventLogCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Event Log', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Clear'),
                  onPressed: () async {
                    final logger = ref.read(smsEventLoggerProvider);
                    await logger.clear();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: ref.read(smsEventLoggerProvider).getEvents(limit: 50),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
                }
                final events = snap.data ?? [];
                if (events.isEmpty) {
                  return Text('No events recorded yet', style: Theme.of(context).textTheme.bodySmall);
                }
                return SizedBox(
                  height: 300,
                  child: ListView.separated(
                    itemCount: events.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final e = events.reversed.elementAt(index);
                      final ts = (e['ts'] as String?)?.split('T').last ?? '';
                      final event = e['event'] as String? ?? '';
                      final detail = e['detail'] as String?;
                      final data = e['data'] as Map<String, dynamic>?;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$ts [$event]', style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
                            if (detail != null) Text(detail, style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant, fontFamily: 'monospace'), maxLines: 1, overflow: TextOverflow.ellipsis),
                            if (data != null) Text(jsonEncode(data), style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant.withAlpha(150), fontFamily: 'monospace'), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Widget _historyCountRow(String label, AsyncValue<List> asyncVal) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        asyncVal.when(
          data: (list) => Text('${list.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
          loading: () => const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          error: (_, __) => const Text('?', style: TextStyle(color: Colors.orange)),
        ),
      ],
    ),
  );
}

Widget _futureCountRow(String label, AsyncValue<int> asyncVal) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        asyncVal.when(
          data: (count) => Text('$count', style: const TextStyle(fontWeight: FontWeight.bold)),
          loading: () => const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          error: (_, __) => const Text('?', style: TextStyle(color: Colors.orange)),
        ),
      ],
    ),
  );
}
