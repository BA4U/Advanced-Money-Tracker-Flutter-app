import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../models/recurring_transaction.dart';
import '../widgets/recurring_modal.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

// Changed to StreamProvider for Real-time Syncing
final recurringStreamProvider = StreamProvider.family<List<RecurringTransaction>, String>((ref, userId) {
  // EDGE CASE FIX: Wait for user sync
  final syncStatus = ref.watch(userSyncProvider);
  if (syncStatus.valueOrNull != true) return const Stream.empty();

  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  return firestore.recurring.where('userId', isEqualTo: activeWorkspaceId).snapshots().map((snapshot) {
    return snapshot.docs
        .map((doc) => RecurringTransaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
        .toList();
  });
});

class ScheduledScreen extends ConsumerWidget {
  const ScheduledScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final recurringAsync = ref.watch(recurringStreamProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);

    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: recurringAsync.when(
        loading: () => const LoadingWidget(message: 'Loading scheduled items...'),
        error: (e, _) => Center(child: Text(ErrorHandler.userFriendlyError(e), style: const TextStyle(color: AppColors.danger))),
        data: (items) => items.isEmpty
            ? EmptyState(
                message: 'Automate your regular expenses and income.', 
                actionLabel: RbacHelper.canCreateScheduled(perms) ? 'Add Recurring' : null, 
                onAction: RbacHelper.canCreateScheduled(perms) ? () => _showAddModal(context) : null,
              )
            : Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(24, 24, 24, 8),
                        child: Text('Manage your recurring expenses and income.',
                          style: TextStyle(fontSize: 18, color: AppColors.white, fontWeight: FontWeight.w500)),
                      ),
                      Expanded(
                        child: isWeb 
                            ? GridView.builder(
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 24,
                                  mainAxisSpacing: 24,
                                  childAspectRatio: 2.2,
                                ),
                                itemCount: items.length,
                                itemBuilder: (context, index) => _RecurringCard(
                                  item: items[index],
                                  onTap: RbacHelper.canEditScheduled(perms) ? () => _showEditModal(context, items[index]) : null,
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                                itemCount: items.length,
                                itemBuilder: (context, index) {
                                  final item = items[index];
                                  return _RecurringCard(
                                    item: item,
                                    onTap: RbacHelper.canEditScheduled(perms) ? () => _showEditModal(context, item) : null,
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
      floatingActionButton: (!isWeb && RbacHelper.canCreateScheduled(perms))
          ? FloatingActionButton(
              onPressed: () => _showAddModal(context),
              backgroundColor: AppColors.primaryColor,
              child: Icon(PhosphorIcons.plus(), color: Colors.white),
            )
          : null,
    );
  }

  void _showAddModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const RecurringModal(),
    );
  }

  void _showEditModal(BuildContext context, RecurringTransaction item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => RecurringModal(item: item),
    );
  }
}

class _RecurringCard extends ConsumerWidget {
  final RecurringTransaction item;
  final VoidCallback? onTap;
  const _RecurringCard({required this.item, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(workspacePermissionsProvider);
    final isDue = item.isProcessingDue;
    final isActive = item.active;
    final color = item.type == 'income' ? AppColors.income : AppColors.expense;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: isActive ? AppColors.surface : AppColors.surface.withOpacity(0.5),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isDue ? AppColors.warning.withOpacity(0.5) : AppColors.border.withOpacity(0.3),
                width: isDue ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44, height: 44,
                      decoration: BoxDecoration(
                        color: (isActive ? color : AppColors.textMuted).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isActive ? PhosphorIcons.clockCounterClockwise() : PhosphorIcons.pause(),
                        color: isActive ? color : AppColors.textMuted,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.description,
                            style: TextStyle(
                              fontWeight: FontWeight.w800, 
                              fontSize: 16, 
                              color: isActive ? AppColors.textMain : AppColors.textMuted,
                              decoration: isActive ? null : TextDecoration.lineThrough,
                            )),
                          Text('${item.frequency.toUpperCase()} • ${item.category}',
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(Formatters.compactCurrency(item.amount),
                          style: TextStyle(
                            fontWeight: FontWeight.w900, 
                            color: isActive ? color : AppColors.textMuted, 
                            fontSize: 16
                          )),
                        if (isDue)
                          const Text('DUE NOW', style: TextStyle(color: AppColors.warning, fontSize: 10, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Icon(PhosphorIcons.calendar(), size: 14, color: AppColors.textMuted),
                    const SizedBox(width: 6),
                    Text(isActive ? 'Next: ${Formatters.date(item.nextDueDate)}' : 'Paused',
                      style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
                    const Spacer(),
                    GestureDetector(
                      onTap: RbacHelper.canEditScheduled(perms) ? () async {
                        final firestore = ref.read(firestoreServiceProvider);
                        await firestore.recurring.doc(item.id).update({'active': !isActive});
                      } : () => RbacHelper.showNoPermissionSnackbar(context),
                      child: _StatusToggle(active: isActive),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusToggle extends StatelessWidget {
  final bool active;
  const _StatusToggle({required this.active});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: (active ? AppColors.success : AppColors.textMuted).withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 8, height: 8,
            decoration: BoxDecoration(
              color: active ? AppColors.success : AppColors.textMuted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(active ? 'ACTIVE' : 'PAUSED', 
            style: TextStyle(color: active ? AppColors.success : AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
