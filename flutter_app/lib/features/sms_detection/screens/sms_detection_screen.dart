import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../transactions/models/category_type.dart';
import '../../transactions/models/transaction.dart' as app;
import '../../workspace/providers/workspace_provider.dart';
import '../models/detected_sms_transaction.dart';
import '../providers/sms_detection_providers.dart';
import '../services/sms_detection_service.dart';
import '../utils/bank_name_helper.dart';
import '../widgets/detected_transaction_tile.dart';
import '../widgets/confirm_transaction_sheet.dart';
import 'sms_debug_screen.dart';
import 'unmatched_sms_screen.dart';

class SmsDetectionScreen extends ConsumerStatefulWidget {
  const SmsDetectionScreen({super.key});

  @override
  ConsumerState<SmsDetectionScreen> createState() =>
      _SmsDetectionScreenState();
}

class _SmsDetectionScreenState extends ConsumerState<SmsDetectionScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  /// Appends a count to a tab label only once it's known and non-zero, so
  /// the labels never flash a placeholder "0" while the providers resolve.
  String _tabLabel(String base, int? count) =>
      (count == null || count == 0) ? base : '$base  $count';

  @override
  Widget build(BuildContext context) {
    final reviewCount = ref.watch(pendingDetectionCountProvider).valueOrNull;
    final addedCount = ref.watch(detectionHistoryProvider).valueOrNull
        ?.where((t) => t.status == 'confirmed')
        .length;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        centerTitle: false,
        // Deliberately NOT "SMS Detection" — the app shell already renders
        // that immediately above, and repeating it was the original clutter
        // complaint. This names what the list below actually contains, so
        // the bar earns its space instead of sitting blank next to a badge.
        //
        // To reword it, change this one string.
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Flexible(
              child: Text(
                'Detected transactions',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.warning.withOpacity(0.15),
                borderRadius: BorderRadius.circular(5),
              ),
              child: const Text(
                'BETA',
                style: TextStyle(
                  color: AppColors.warning,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ],
        ),
        actions: [
          // One menu instead of three icons. A refresh glyph, a badged
          // question mark and an overflow dot all sat next to each other
          // with no labels — impossible to tell apart at a glance. Words in
          // a menu are slower to reach but actually comprehensible, and the
          // two things worth doing often (scan, open unrecognized) also have
          // direct routes: pull-to-refresh on the list, and a labelled chip
          // under the tabs.
          Consumer(
            builder: (context, ref, _) {
              final scanning = ref.watch(smsScanInProgressProvider);
              final unmatched =
                  ref.watch(unmatchedSmsCountProvider).valueOrNull ?? 0;
              return PopupMenuButton<String>(
                enabled: !scanning,
                icon: scanning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.more_vert),
                tooltip: scanning ? 'Scanning…' : 'More',
                onSelected: (value) {
                  switch (value) {
                    case 'scan':
                      _scanInbox();
                    case 'rescan_low':
                      _scanInbox(rescanLowConfidence: true);
                    case 'unmatched':
                      Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const UnmatchedSmsScreen()));
                    case 'clear':
                      _confirmClearHistory();
                    case 'debug':
                      Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const SmsDebugScreen()));
                  }
                },
                itemBuilder: (context) => [
                  _menuItem('scan', Icons.refresh, 'Scan inbox'),
                  _menuItem(
                      'rescan_low', Icons.restart_alt, 'Re-check low matches'),
                  const PopupMenuDivider(),
                  _menuItem('unmatched', Icons.help_outline,
                      'Unrecognized messages', trailing: '$unmatched'),
                  const PopupMenuDivider(),
                  _menuItem('clear', Icons.delete_outline, 'Clear history'),
                  _menuItem('debug', Icons.bug_report, 'Debug'),
                ],
              );
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            // Counts belong on the labels: they're durable facts, correct on
            // every tab, and putting them here is what frees the scan-result
            // snackbar from having to stay on screen to convey them.
            Tab(text: _tabLabel('Review', reviewCount)),
            Tab(text: _tabLabel('Added', addedCount)),
            const Tab(text: 'Removed'),
          ],
        ),
      ),
      body: Column(
        children: [
          const _DetectionHealthStrip(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _PendingTab(onConfirm: _handleConfirm, onScan: _scanInbox),
                _AddedTab(onEdit: _handleEdit, onRemove: _handleRemove),
                const _RemovedTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Menu rows are built rather than written out: five near-identical
  /// icon+label+overflow-guard blocks inline made the app bar unreadable.
  PopupMenuItem<String> _menuItem(String value, IconData icon, String label,
      {String? trailing}) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 10),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            Text(trailing,
                style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }

  /// Every message on this screen goes through here so none of them can
  /// linger. `ScaffoldMessenger` lives above the navigator, so a snackbar
  /// shown without hiding the previous one queues behind it and survives
  /// route changes — that's what left a three-minute-old scan result parked
  /// on screen. Hiding first plus a short duration keeps it transient, and
  /// horizontal dismiss lets it be swiped away immediately.
  void _showTransient(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.horizontal,
        action: action,
      ),
    );
  }

  Future<void> _scanInbox({bool rescanLowConfidence = false}) async {
    final service = ref.read(smsDetectionServiceProvider);
    final enabled = ref.read(smsDetectionEnabledProvider);

    if (!enabled) {
      _showTransient('Enable SMS detection in Settings first');
      return;
    }

    ref.read(smsScanInProgressProvider.notifier).state = true;

    try {
      final result = await service.scanInbox(
        limit: 200,
        rescanLowConfidence: rescanLowConfidence,
      );
      if (mounted) {
        ref.invalidate(pendingDetectionsProvider);
        ref.invalidate(pendingDetectionCountProvider);
        ref.invalidate(detectionHistoryProvider);
        ref.invalidate(unmatchedSmsProvider);

        if (result.status == SmsScanStatus.permissionDenied) {
          _showTransient(
            'SMS permission not granted',
            action: SnackBarAction(
              label: 'Grant',
              onPressed: () => service.requestSmsPermission(),
            ),
          );
        } else {
          // Short and scannable. The durable numbers live on the tab labels
          // and the toolbar badge, so this only reports what the scan just
          // did — it needn't persist or carry a Review action.
          final parts = <String>[];
          if (result.matchedCount > 0) parts.add('${result.matchedCount} added');
          if (result.reviewCount > 0) {
            parts.add('${result.reviewCount} to review');
          }
          if (result.unmatchedCount > 0) {
            parts.add('${result.unmatchedCount} unrecognized');
          }

          _showTransient(result.foundNothing
              ? 'Scanned ${result.scannedCount} — nothing new'
              : 'Scanned ${result.scannedCount} — ${parts.join(', ')}');
        }
      }
    } catch (e) {
      if (mounted) _showTransient('Couldn\'t scan: $e');
    } finally {
      if (mounted) {
        ref.read(smsScanInProgressProvider.notifier).state = false;
      }
    }
  }

  /// Only reached for the rare detection that couldn't be auto-added (no
  /// amount parsed, or no matching category exists yet) — the user manually
  /// completes it here.
  Future<void> _handleConfirm(DetectedSmsTransaction txn) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ConfirmTransactionSheet(
        transaction: txn,
        onConfirm: ({
          required double amount,
          required CategoryType category,
          required String type,
        }) async {
          final user = ref.read(currentUserProvider);
          if (user == null) return;
          final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
          final displayName = txn.parsedMerchant ?? prettyBankName(txn.sender);

          final realTxnId = await ref.read(firestoreServiceProvider).addTransaction(
                app.Transaction(
                  amount: amount,
                  category: category.name,
                  categoryId: category.id,
                  categoryType: category.transactionType,
                  date: txn.receivedAt,
                  note: displayName,
                  type: type,
                  userId: user.uid,
                  workspaceId: workspaceId,
                  icon: category.icon,
                  detectedFromSms: true,
                ),
              );

          final service = ref.read(smsDetectionServiceProvider);
          await service.confirmTransaction(txn.id, realTxnId, null);
          ref.invalidate(pendingDetectionsProvider);
          ref.invalidate(pendingDetectionCountProvider);
          ref.invalidate(detectionHistoryProvider);
        },
      ),
    );

    if (result == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction added')),
      );
      ref.invalidate(pendingDetectionsProvider);
      ref.invalidate(pendingDetectionCountProvider);
    }
  }

  /// Edits an already auto-added transaction's amount/type/category.
  Future<void> _handleEdit(DetectedSmsTransaction txn) async {
    final firestoreService = ref.read(firestoreServiceProvider);
    final realTxnId = txn.confirmedTransactionId;
    if (realTxnId == null) return;

    final doc = await firestoreService.transactions.doc(realTxnId).get();
    if (!doc.exists || !mounted) return;
    final oldTxn =
        app.Transaction.fromMap(doc.data() as Map<String, dynamic>, doc.id);

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ConfirmTransactionSheet(
        transaction: txn,
        onConfirm: ({
          required double amount,
          required CategoryType category,
          required String type,
        }) async {
          final newTxn = app.Transaction(
            id: oldTxn.id,
            amount: amount,
            category: category.name,
            categoryId: category.id,
            categoryType: category.transactionType,
            date: oldTxn.date,
            note: oldTxn.note,
            type: type,
            userId: oldTxn.userId,
            workspaceId: oldTxn.workspaceId,
            icon: category.icon,
            detectedFromSms: true,
          );
          await firestoreService.updateTransaction(oldTxn, newTxn);
        },
      ),
    );

    if (result == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction updated')),
      );
    }
  }

  Future<void> _handleRemove(DetectedSmsTransaction txn) async {
    await ref.read(removeAutoAddedTransactionProvider)(txn.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction removed')),
      );
    }
  }

  void _confirmClearHistory() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear history'),
        content: const Text(
            'Remove all detected SMS transactions from history?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              final service = ref.read(smsDetectionServiceProvider);
              await service.clearHistory();
              if (mounted) {
                ref.invalidate(pendingDetectionsProvider);
                ref.invalidate(pendingDetectionCountProvider);
                ref.invalidate(detectionHistoryProvider);
                Navigator.pop(context);
              }
            },
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }
}

/// Slim screen-level status line replacing two full-width banners that
/// together took ~340px and never went away. Collapses to nothing once both
/// permissions are granted — previously there was no state in which this
/// screen was free of warnings.
/// Compact tappable pill used for the secondary status row under the tabs.
class _StatusChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _StatusChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withAlpha(24),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withAlpha(80)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetectionHealthStrip extends ConsumerWidget {
  const _DetectionHealthStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listenerOk =
        ref.watch(notificationListenerEnabledProvider).valueOrNull ?? true;
    final batteryOk = ref.watch(batteryExemptProvider).valueOrNull ?? true;

    final issues = <_HealthIssue>[
      if (!listenerOk)
        const _HealthIssue(
          title: 'Notification access',
          detail: 'Lets us read bank alerts from apps that don\'t send an SMS.',
          actionLabel: 'Enable',
          severe: true,
        ),
      if (!batteryOk)
        const _HealthIssue(
          title: 'Background activity',
          detail: 'Stops Android pausing detection while the app is closed.',
          actionLabel: 'Allow',
          severe: false,
        ),
    ];

    final unmatched = ref.watch(unmatchedSmsCountProvider).valueOrNull ?? 0;
    if (issues.isEmpty && unmatched == 0) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final amber = scheme.tertiary;

    // Two labelled chips on one line, replacing a full-width banner plus a
    // badged question-mark icon in the app bar. Both are secondary — worth
    // seeing, never worth a third of the screen — and a word beats a glyph
    // for something as unguessable as "unrecognized messages".
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Row(
        children: [
          if (issues.isNotEmpty)
            Flexible(
              child: _StatusChip(
                icon: Icons.warning_amber_rounded,
                // Short enough to sit beside the unrecognized chip without
                // either truncating on a 390dp screen.
                label: issues.length == 1
                    ? '1 setup issue'
                    : '${issues.length} setup issues',
                color: amber,
                onTap: () => _showHealthSheet(context, ref, issues),
              ),
            ),
          if (issues.isNotEmpty && unmatched > 0) const SizedBox(width: 8),
          if (unmatched > 0)
            Flexible(
              child: _StatusChip(
                icon: Icons.help_outline,
                label: '$unmatched unrecognized',
                color: AppColors.textMuted,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const UnmatchedSmsScreen())),
              ),
            ),
        ],
      ),
    );
  }

  void _showHealthSheet(
      BuildContext context, WidgetRef ref, List<_HealthIssue> issues) {
    final service = ref.read(smsDetectionServiceProvider);
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withAlpha(70),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Detection health',
                  style: Theme.of(sheetContext)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(
                'Detection works without these, but you may miss transactions that arrive while the app is closed.',
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant, height: 1.45),
              ),
              const SizedBox(height: 16),
              for (final issue in issues) ...[
                _HealthIssueRow(
                  issue: issue,
                  onAction: () async {
                    Navigator.pop(sheetContext);
                    if (issue.severe) {
                      await service.requestNotificationAccess();
                    } else {
                      await service.requestBatteryOptimizationExemption();
                    }
                    // The permission is granted on a system screen, so the
                    // cached values are stale the moment we return.
                    ref.invalidate(notificationListenerEnabledProvider);
                    ref.invalidate(batteryExemptProvider);
                  },
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _HealthIssue {
  final String title;
  final String detail;
  final String actionLabel;
  final bool severe;

  const _HealthIssue({
    required this.title,
    required this.detail,
    required this.actionLabel,
    required this.severe,
  });
}

class _HealthIssueRow extends StatelessWidget {
  final _HealthIssue issue;
  final VoidCallback onAction;

  const _HealthIssueRow({required this.issue, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withAlpha(90),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withAlpha(120)),
      ),
      child: Row(
        children: [
          // Severity survives the collapse as a rail rather than as the
          // whole banner's background colour.
          Container(
            width: 3,
            height: 38,
            decoration: BoxDecoration(
              color: issue.severe ? scheme.error : scheme.tertiary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(issue.title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(issue.detail,
                    style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: const Size(0, 0),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(issue.actionLabel,
                style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }
}

class _PendingTab extends ConsumerWidget {
  final void Function(DetectedSmsTransaction) onConfirm;
  final Future<void> Function({bool rescanLowConfidence}) onScan;

  const _PendingTab({required this.onConfirm, required this.onScan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingAsync = ref.watch(pendingDetectionsProvider);
    final scanInProgress = ref.watch(smsScanInProgressProvider);

    return pendingAsync.when(
      data: (txns) {
        if (txns.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.sms_outlined,
                    size: 64, color: Theme.of(context).colorScheme.onSurfaceVariant.withAlpha(100)),
                const SizedBox(height: 16),
                Text('Nothing needs review',
                    style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 8),
                Text(
                  'Detected transactions are added automatically — this tab\nonly shows ones we couldn\'t add on their own.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  // Previously called scanInbox() directly: no progress
                  // state, no result message, no error surfaced — which is
                  // exactly why tapping it looked like nothing happened.
                  onPressed: scanInProgress ? null : () => onScan(),
                  icon: scanInProgress
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.search),
                  label:
                      Text(scanInProgress ? 'Scanning...' : 'Scan SMS Inbox'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: scanInProgress ? null : () => onScan(rescanLowConfidence: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Rescan low-confidence'),
                ),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () => onScan(),
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: txns.length,
            itemBuilder: (context, index) {
              final txn = txns[index];
              return DetectedTransactionTile(
                transaction: txn,
                onConfirm: () => onConfirm(txn),
                onIgnore: () async {
                  final service = ref.read(smsDetectionServiceProvider);
                  await service.ignoreTransaction(txn.id);
                  ref.invalidate(pendingDetectionsProvider);
                  ref.invalidate(pendingDetectionCountProvider);
                  // The "Removed" tab reads detectionHistoryProvider, so
                  // without this the ignored item left Review but never
                  // appeared under Removed — it just seemed to vanish.
                  ref.invalidate(detectionHistoryProvider);
                },
              );
            },
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }
}

class _AddedTab extends ConsumerWidget {
  final void Function(DetectedSmsTransaction) onEdit;
  final void Function(DetectedSmsTransaction) onRemove;

  const _AddedTab({required this.onEdit, required this.onRemove});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(detectionHistoryProvider);

    return historyAsync.when(
      data: (txns) {
        final added = txns.where((t) => t.status == 'confirmed').toList();

        if (added.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_circle_outline,
                    size: 64,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurfaceVariant
                        .withAlpha(100)),
                const SizedBox(height: 16),
                Text('No auto-added transactions yet',
                    style: Theme.of(context).textTheme.bodyLarge),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: added.length,
          itemBuilder: (context, index) => DetectedTransactionTile(
            transaction: added[index],
            onEdit: () => onEdit(added[index]),
            onIgnore: () => onRemove(added[index]),
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }
}

class _RemovedTab extends ConsumerWidget {
  const _RemovedTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(detectionHistoryProvider);

    return historyAsync.when(
      data: (txns) {
        final removed = txns
            .where((t) => t.status == 'ignored' || t.status == 'removed')
            .toList();

        if (removed.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.cancel_outlined,
                    size: 64,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurfaceVariant
                        .withAlpha(100)),
                const SizedBox(height: 16),
                Text('No removed transactions',
                    style: Theme.of(context).textTheme.bodyLarge),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: removed.length,
          itemBuilder: (context, index) => DetectedTransactionTile(
            transaction: removed[index],
            onRestore: () async {
              final repo = ref.read(smsDetectionRepositoryProvider);
              await repo.restoreToPending(removed[index].id);
              ref.invalidate(pendingDetectionsProvider);
              ref.invalidate(pendingDetectionCountProvider);
              ref.invalidate(detectionHistoryProvider);
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(
                    content: Text('Moved back to Review'),
                    duration: Duration(seconds: 2),
                    behavior: SnackBarBehavior.floating,
                    dismissDirection: DismissDirection.horizontal,
                  ));
              }
            },
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }
}
