import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../models/loan.dart';
import '../widgets/loan_modal.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

// Changed to StreamProvider for Real-time Syncing
final loansStreamProvider = StreamProvider.family<List<Loan>, String>((ref, userId) {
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

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: loansAsync.when(
        loading: () => const LoadingWidget(message: 'Calculating your debts...'),
        error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
        data: (loans) => loans.isEmpty
            ? EmptyState(
                message: 'No loans yet', 
                actionLabel: RbacHelper.canCreateLoans(perms) ? 'Add Loan' : null, 
                onAction: RbacHelper.canCreateLoans(perms) ? () => _showAddLoan(context) : null,
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: loans.length,
                itemBuilder: (context, index) {
                  final loan = loans[index];
                  return _LoanCard(
                    loan: loan,
                    onTap: RbacHelper.canEditLoans(perms) ? () => _showEditLoan(context, loan) : null,
                  );
                },
              ),
      ),
      floatingActionButton: RbacHelper.canCreateLoans(perms)
          ? FloatingActionButton(
              onPressed: () => _showAddLoan(context),
              backgroundColor: AppColors.primaryColor,
              child: Icon(PhosphorIcons.plus(), color: Colors.white),
            )
          : null,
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

class _LoanCard extends StatelessWidget {
  final Loan loan;
  final VoidCallback? onTap;
  const _LoanCard({required this.loan, this.onTap});

  @override
  Widget build(BuildContext context) {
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
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(Formatters.compactCurrency(loan.remainingAmount),
                          style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.danger, fontSize: 16)),
                        Text('of ${Formatters.compactCurrency(loan.totalAmount)}',
                          style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                      ],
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
                  children: [
                    _LoanInfo(label: 'EMI', value: Formatters.compactCurrency(loan.emiAmount)),
                    const Spacer(),
                    _LoanInfo(label: 'Interest', value: '${loan.interestRate.toStringAsFixed(1)}%'),
                    const Spacer(),
                    _LoanInfo(label: 'Progress', value: '${(loan.progress * 100).toStringAsFixed(0)}%'),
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
