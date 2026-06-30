import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/suggestion_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../models/loan.dart';
import '../widgets/loan_modal.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../dashboard/screens/dashboard_screen.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

// Changed to StreamProvider for Real-time Syncing
final loansStreamProvider = StreamProvider.family<List<Loan>, String>((ref, userId) {
  // EDGE CASE FIX: Wait for user sync
  final syncStatus = ref.watch(userSyncProvider);
  if (syncStatus.valueOrNull != true) return const Stream.empty();

  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  return firestore.userLoans(activeWorkspaceId).snapshots().map((snapshot) {
    return snapshot.docs
        .map((doc) => Loan.fromMap(doc.data() as Map<String, dynamic>, doc.id))
        .toList();
  });
});

final loanIcons = {
  'Housing': PhosphorIcons.house(),
  'Vehicle': PhosphorIcons.car(),
  'Education': PhosphorIcons.bookOpen(),
  'Personal': PhosphorIcons.user(),
  'Business': PhosphorIcons.briefcase(),
  'Other': PhosphorIcons.coin(),
};

class LoansScreen extends ConsumerWidget {
  const LoansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final loansAsync = ref.watch(loansStreamProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);

    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: loansAsync.when(
        loading: () => const LoadingWidget(message: 'Calculating your debts...'),
        error: (e, _) => Center(child: Text(ErrorHandler.userFriendlyError(e), style: const TextStyle(color: AppColors.danger))),
        data: (loans) => loans.isEmpty
            ? EmptyState(
                message: 'No loans yet', 
                actionLabel: RbacHelper.canCreateLoans(perms) ? 'Add Loan' : null, 
                onAction: RbacHelper.canCreateLoans(perms) ? () => _showAddLoan(context) : null,
              )
            : Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      Text('Manage debts, track interest, and plan repayments.', 
                        style: const TextStyle(fontSize: 18, color: AppColors.white, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 16),
                      if (isWeb)
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 24,
                            mainAxisSpacing: 24,
                            childAspectRatio: 1.5,
                          ),
                          itemCount: loans.length,
                          itemBuilder: (context, index) => _LoanCard(
                            loan: loans[index],
                            onTap: RbacHelper.canEditLoans(perms) ? () => _showEditLoan(context, loans[index]) : null,
                          ),
                        )
                      else
                        ...loans.map((loan) => _LoanCard(
                          loan: loan,
                          onTap: RbacHelper.canEditLoans(perms) ? () => _showEditLoan(context, loan) : null,
                        )),
                      const SizedBox(height: 24),
                      if (RbacHelper.canCreateLoans(perms))
                        _buildAddLoanButton(context, isWeb),
                      const SizedBox(height: 100),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildAddLoanButton(BuildContext context, bool isWeb) {
    return Center(
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(maxWidth: isWeb ? 400 : double.infinity),
        child: ElevatedButton.icon(
          onPressed: () => _showAddLoan(context),
          icon: Icon(PhosphorIcons.plus(PhosphorIconsStyle.bold), size: 20),
          label: const Text('ADD LOAN & EMI', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 1)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            elevation: 8,
            shadowColor: AppColors.primaryColor.withOpacity(0.4),
          ),
        ),
      ),
    );
  }

  void _showAddLoan(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const LoanModal(),
    );
  }

  void _showEditLoan(BuildContext context, Loan loan) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => LoanModal(loan: loan),
    );
  }
}

class _LoanCard extends ConsumerWidget {
  final Loan loan;
  final VoidCallback? onTap;
  const _LoanCard({required this.loan, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border.withOpacity(0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.info.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        loanIcons[loan.category] ?? PhosphorIcons.coin(),
                        color: AppColors.info, size: 22,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(loan.name,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: AppColors.textMain)),
                          Text(loan.category,
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
                        ],
                      ),
                    ),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(Formatters.compactCurrency(loan.remainingAmount),
                            style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.danger, fontSize: 16),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text('of ${Formatters.compactCurrency(loan.totalAmount)}',
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: loan.progress,
                    backgroundColor: AppColors.bgElevated,
                    valueColor: const AlwaysStoppedAnimation(AppColors.info),
                    minHeight: 8,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: _LoanInfo(label: 'EMI', value: Formatters.compactCurrency(loan.emiAmount))),
                    Expanded(child: Center(child: _LoanInfo(label: 'Interest', value: '${loan.interestRate.toStringAsFixed(1)}%'))),
                    Expanded(child: Align(alignment: Alignment.centerRight, child: _LoanInfo(label: 'Progress', value: '${(loan.progress * 100).toStringAsFixed(0)}%'))),
                  ],
                ),
                
                // --- LATE PAYMENT RISK SECTION ---
                const SizedBox(height: 20),
                StreamBuilder<Map<String, dynamic>>(
                  stream: ref.read(suggestionServiceProvider).configStream,
                  builder: (context, snapshot) {
                    final config = snapshot.data ?? {};
                    return FutureBuilder<DocumentSnapshot>(
                      future: ref.read(firestoreServiceProvider).userDoc(user?.uid ?? '').get(),
                      builder: (context, userSnap) {
                        final userData = userSnap.data?.data() as Map<String, dynamic>? ?? {};
                        final tier = userData['tier'] ?? 'free';
                        
                        final suggestion = ref.read(suggestionServiceProvider).getLoanSuggestion(
                          config: config,
                          tier: tier,
                          impact: loan.singleMissedPaymentImpact,
                          projectedBalance: loan.projectedBalanceAfterMiss,
                        );

                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => context.push('/subscription'),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.danger.withOpacity(0.05),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: AppColors.danger.withOpacity(0.1)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Icon(PhosphorIcons.warningCircle(PhosphorIconsStyle.fill), color: AppColors.danger, size: 16),
                                            const SizedBox(width: 8),
                                            const Flexible(
                                              child: Text('If you miss this payment:', 
                                                style: TextStyle(color: AppColors.danger, fontSize: 11, fontWeight: FontWeight.bold),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text('+${Formatters.compactCurrency(loan.singleMissedPaymentImpact)}',
                                        style: const TextStyle(color: AppColors.danger, fontSize: 12, fontWeight: FontWeight.w900)),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          suggestion,
                                          style: const TextStyle(color: AppColors.textMain, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(PhosphorIcons.caretRight(), color: AppColors.danger, size: 14),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }
                    );
                  }
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoanInfo extends StatelessWidget {
  final String label;
  final String value;

  const _LoanInfo({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textMain)),
      ],
    );
  }
}
