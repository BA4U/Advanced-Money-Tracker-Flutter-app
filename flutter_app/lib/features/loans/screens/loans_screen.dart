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
import '../../premium/open_paywall.dart';
import '../widgets/loan_modal.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../dashboard/screens/dashboard_screen.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

// Changed to StreamProvider for Real-time Syncing
final loansStreamProvider = StreamProvider.family<List<Loan>, String>((ref, userId) {
  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  final query = firestore.loans.where('workspaceId', isEqualTo: activeWorkspaceId);

  return query.snapshots().map((snapshot) {
    return snapshot.docs
        .map((doc) => Loan.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
        .toList();
  }).handleError((e) {
    debugPrint('Loans stream error (handled): $e');
    return <Loan>[];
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
    if (user == null) return const SizedBox.shrink();

    final loansAsync = ref.watch(loansStreamProvider(user.uid));
    final loans = loansAsync.valueOrNull ?? [];
    final isLoading = loansAsync.isLoading && loans.isEmpty;
    final perms = ref.watch(workspacePermissionsProvider);

    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: loans.isEmpty && !isLoading
          ? EmptyState(
              message: 'Track money you lend or borrow in one clean place.',
              actionLabel: 'Add Loan',
              onAction: RbacHelper.canCreateLoans(perms)
                  ? () => _showAddLoan(context)
                  : () => RbacHelper.showNoPermissionSnackbar(context),
              actionDisabled: !RbacHelper.canCreateLoans(perms),
            )
          : Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const Text('Manage debts, track interest, and plan repayments.',
                        style: TextStyle(fontSize: 18, color: AppColors.white, fontWeight: FontWeight.w500)),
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
                          onTap: RbacHelper.canEditLoans(perms)
                              ? () => _showEditLoan(context, loans[index])
                              : () => RbacHelper.showNoPermissionSnackbar(context),
                        ),
                      )
                    else
                      ...loans.map((loan) => _LoanCard(
                            loan: loan,
                            onTap: RbacHelper.canEditLoans(perms)
                                ? () => _showEditLoan(context, loan)
                                : () => RbacHelper.showNoPermissionSnackbar(context),
                          )),
                      const SizedBox(height: 24),
                      _buildAddLoanButton(context, isWeb, RbacHelper.canCreateLoans(perms)),
                      const SizedBox(height: 32),
                      _buildSmartAdviceSection(context, loans, isWeb),
                      const SizedBox(height: 100),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildSmartAdviceSection(BuildContext context, List<Loan> loans, bool isWeb) {
    final totalRemaining = loans.fold(0.0, (sum, l) => sum + l.remainingAmount);
    final totalEmi = loans.fold(0.0, (sum, l) => sum + l.emiAmount);
    final loanCount = loans.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primaryColor.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primaryColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(PhosphorIcons.lightbulb(PhosphorIconsStyle.fill), color: AppColors.primaryColor, size: 22),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('AI Loan Analysis',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.textMain)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            loanCount > 0
              ? 'You have $loanCount loan(s) with ${Formatters.compactCurrency(totalRemaining)} remaining and ${Formatters.compactCurrency(totalEmi)}/month in EMIs. Get AI strategies to reduce debt faster.'
              : 'Add your first loan and let AI help you plan the fastest repayment strategy.',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                final contextStr = loanCount > 0
                  ? 'I have $loanCount loans with ${Formatters.compactCurrency(totalRemaining)} remaining and total EMI of ${Formatters.compactCurrency(totalEmi)}/month.'
                  : 'I want to learn about managing loans effectively.';
                final question = loanCount > 0
                  ? 'Analyze my loans and suggest the fastest repayment strategy.'
                  : 'How should I manage loans wisely?';
                context.push('/ai-coach', extra: {'context': contextStr, 'question': question});
              },
              icon: Icon(PhosphorIcons.robot(), size: 18),
              label: Text('Ask AI Coach'.toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddLoanButton(BuildContext context, bool isWeb, bool canCreate) {
    return Center(
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(maxWidth: isWeb ? 400 : double.infinity),
        child: Opacity(
          opacity: canCreate ? 1.0 : 0.45,
          child: ElevatedButton.icon(
            onPressed: canCreate ? () => _showAddLoan(context) : () => RbacHelper.showNoPermissionSnackbar(context),
            icon: Icon(canCreate ? PhosphorIcons.plus(PhosphorIconsStyle.bold) : PhosphorIcons.lock(), size: 20),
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

                        final isPremium = tier == 'premium' || tier == 'pro';

                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              if (isPremium) {
                                final contextStr = 'I have a loan of ${Formatters.compactCurrency(loan.remainingAmount)} with EMI of ${Formatters.compactCurrency(loan.emiAmount)}. Missing a payment would cost ${Formatters.compactCurrency(loan.singleMissedPaymentImpact)} extra.';
                                final question = 'Analyze my loan and suggest the fastest repayment strategy.';
                                context.push('/ai-coach', extra: {'context': contextStr, 'question': question});
                              } else {
                                openPaywall(context);
                              }
                            },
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
        Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textMain), overflow: TextOverflow.ellipsis),
      ],
    );
  }
}
