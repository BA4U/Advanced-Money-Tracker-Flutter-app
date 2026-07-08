import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../providers/activity_log_provider.dart';
import '../../../core/services/auth_service.dart';
import '../models/activity_log.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class ActivityLogsScreen extends ConsumerWidget {
  const ActivityLogsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final logsAsync = ref.watch(activityLogsProvider(user.uid));
    final logs = logsAsync.valueOrNull ?? [];
    final isLoading = logsAsync.isLoading && logs.isEmpty;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'Monitor account activity and changes',
            maxLines: 1,
            style: TextStyle(
              fontSize: 15,
              color: AppColors.white,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        backgroundColor: Colors.transparent,
        centerTitle: false,
      ),
      body: logs.isEmpty && !isLoading
          ? const EmptyState(message: 'No activity recorded yet')
          : ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              itemCount: logs.length,
              itemBuilder: (context, index) => _LogItem(log: logs[index]),
            ),
    );
  }

  Widget _buildLogList(List<ActivityLog> logs) {
    if (logs.isEmpty) {
      return const EmptyState(message: 'No activity recorded yet');
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      itemCount: logs.length,
      itemBuilder: (context, index) => _LogItem(log: logs[index]),
    );
  }

  Widget _buildErrorState(BuildContext context, WidgetRef ref, String uid, Object e) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(PhosphorIcons.shieldWarning(), size: 48, color: AppColors.danger),
            const SizedBox(height: 16),
            const Text('Syncing Protected Logs', 
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
            const SizedBox(height: 8),
            Text('Syncing history... (${ErrorHandler.userFriendlyError(e)})',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => ref.invalidate(activityLogsProvider(uid)),
              child: const Text('Retry Sync'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogItem extends StatelessWidget {
  final ActivityLog log;
  const _LogItem({required this.log});

  void _showDetails(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(PhosphorIcons.info(), color: AppColors.primaryColor, size: 24),
                  ),
                  const SizedBox(width: 16),
                  const Text('Activity Details', 
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                ],
              ),
              const SizedBox(height: 24),
              _DetailField(label: 'Action', value: '${log.action.toUpperCase()} ${log.entityType.toUpperCase()}'),
              _DetailField(label: 'Target', value: log.entityName),
              _DetailField(label: 'By', value: log.userName),
              if (log.userEmail != null && log.userEmail!.isNotEmpty)
                _DetailField(label: 'Email', value: log.userEmail!),
              _DetailField(label: 'Date', value: Formatters.date(log.timestamp)),
              _DetailField(label: 'Time', value: _formatTime(log.timestamp)),
              if (log.details != null && log.details!.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Data Change:', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColors.bgDeep,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border.withOpacity(0.3)),
                  ),
                  child: Text(
                    const JsonEncoder.withIndent('  ').convert(log.details),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: AppColors.textMain),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.bgElevated,
                    foregroundColor: AppColors.textMain,
                  ),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    IconData icon;
    Color color;

    switch (log.action) {
      case 'created':
        icon = PhosphorIcons.plusCircle();
        color = AppColors.success;
        break;
      case 'updated':
        icon = PhosphorIcons.pencilCircle();
        color = AppColors.primaryColor;
        break;
      case 'deleted':
        icon = PhosphorIcons.trash();
        color = AppColors.danger;
        break;
      default:
        icon = PhosphorIcons.info();
        color = AppColors.textMuted;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: () => _showDetails(context),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border.withOpacity(0.2)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RichText(
                        text: TextSpan(
                          style: const TextStyle(color: AppColors.textMain, fontSize: 14),
                          children: [
                            TextSpan(text: log.userName, style: const TextStyle(fontWeight: FontWeight.bold)),
                            TextSpan(text: ' ${log.action} '),
                            TextSpan(text: log.entityType, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryColor)),
                            TextSpan(text: ': ${log.entityName}'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (log.details != null && log.details!['amount'] != null)
                        Text(
                          'Amount: ${Formatters.compactCurrency((log.details!['amount'] as num).toDouble())}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        Formatters.dateShort(log.timestamp) + ' at ' + _formatTime(log.timestamp),
                        style: const TextStyle(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatTime(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}

class _DetailField extends StatelessWidget {
  final String label;
  final String value;
  const _DetailField({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(color: AppColors.textMain, fontSize: 15, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
