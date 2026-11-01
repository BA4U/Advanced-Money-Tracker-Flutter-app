import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/offline_sync_service.dart';
import '../../../core/utils/error_handler.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../transactions/providers/category_provider.dart';
import '../models/loan.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/widgets/option_picker_sheet.dart';

class LoanModal extends ConsumerStatefulWidget {
  final Loan? loan;
  const LoanModal({super.key, this.loan});

  @override
  ConsumerState<LoanModal> createState() => _LoanModalState();
}

class _LoanModalState extends ConsumerState<LoanModal> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _totalAmountController;
  late TextEditingController _remainingAmountController;
  late TextEditingController _emiAmountController;
  late TextEditingController _interestRateController;
  late int _nextPaymentDay;
  late String _category;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.loan?.name ?? '');
    _totalAmountController = TextEditingController(text: widget.loan?.totalAmount.toString() ?? '');
    _remainingAmountController = TextEditingController(text: widget.loan?.remainingAmount.toString() ?? '');
    _emiAmountController = TextEditingController(text: widget.loan?.emiAmount.toString() ?? '');
    _interestRateController = TextEditingController(text: widget.loan?.interestRate.toString() ?? '');
    _nextPaymentDay = widget.loan?.nextPaymentDay ?? 1;
    _category = widget.loan?.category ?? 'Other';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _totalAmountController.dispose();
    _remainingAmountController.dispose();
    _emiAmountController.dispose();
    _interestRateController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    final loan = Loan(
      id: widget.loan?.id,
      userId: user.uid,
      workspaceId: workspaceId,
      name: _nameController.text,
      totalAmount: double.parse(_totalAmountController.text),
      remainingAmount: double.parse(_remainingAmountController.text),
      emiAmount: double.parse(_emiAmountController.text),
      interestRate: double.parse(_interestRateController.text),
      nextPaymentDay: _nextPaymentDay,
      category: _category,
      startDate: widget.loan?.startDate ?? DateTime.now().millisecondsSinceEpoch,
      endDate: widget.loan?.endDate ?? DateTime.now().add(const Duration(days: 365)).millisecondsSinceEpoch,
      createdAt: widget.loan?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
    );

    try {
      final firestore = ref.read(firestoreServiceProvider);
      final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

      if (widget.loan == null) {
        final saveFuture = firestore.loans.add(loan.toMap());
        if (isOffline) {
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          try {
            await saveFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Loan save: server ack pending, local write committed.');
          }
        }
        
        // Schedule Notification (non-blocking)
        ref.read(localNotificationServiceProvider).scheduleLoanReminder(
          loanId: 'offline_temp_${DateTime.now().millisecondsSinceEpoch}',
          loanName: loan.name,
          amount: loan.emiAmount,
          dayOfMonth: loan.nextPaymentDay,
        );

        // Log activity non-blocking
        unawaited(firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'created',
          entityType: 'loan',
          entityName: loan.name,
          details: {'totalAmount': loan.totalAmount, 'emiAmount': loan.emiAmount},
        ).catchError((e) => debugPrint('Log error: $e')));
      } else {
        final updateFuture = firestore.loans.doc(loan.id).update(loan.toMap());
        if (isOffline) {
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          try {
            await updateFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Loan update: server ack pending, local write committed.');
          }
        }
        
        // Re-schedule Notification
        ref.read(localNotificationServiceProvider).scheduleLoanReminder(
          loanId: loan.id!,
          loanName: loan.name,
          amount: loan.emiAmount,
          dayOfMonth: loan.nextPaymentDay,
        );

        // Log activity non-blocking
        unawaited(firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'updated',
          entityType: 'loan',
          entityName: loan.name,
          details: {'remainingAmount': loan.remainingAmount},
        ).catchError((e) => debugPrint('Log error: $e')));
      }
      
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isOffline
                ? 'Loan details saved locally. Will sync when online.'
                : (widget.loan == null ? '🎉 Loan created!' : '✅ Loan updated!')),
            backgroundColor: isOffline ? AppColors.warning : AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ErrorHandler.userFriendlyError(e)), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _handleOfflineSave(BuildContext context) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Loan details saved locally. Will sync when online.'),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(workspacePermissionsProvider);
    final categoriesAsync = ref.watch(categoryTypesProvider);

    return Container(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: categoriesAsync.when(
        loading: () => const SizedBox(height: 300, child: Center(child: CircularProgressIndicator())),
        error: (e, _) => Center(child: Text(ErrorHandler.userFriendlyError(e))),
        data: (allCategories) {
          final loanCategories = allCategories
              .where((c) => c.transactionType == 'loan')
              .map((c) => c.name)
              .toList();

          if (loanCategories.isEmpty) {
            loanCategories.add('Other');
          }

          if (!loanCategories.contains(_category)) {
            _category = loanCategories.first;
          }

          return SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(widget.loan == null ? 'Track New Loan' : 'Edit Loan',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textMain),
                            overflow: TextOverflow.ellipsis),
                      ),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(PhosphorIcons.x(), color: AppColors.textMuted),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _nameController,
                    maxLength: 30,
                    keyboardType: TextInputType.name,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z\s]'))],
                    decoration: InputDecoration(
                      labelText: 'Loan Name',
                      hintText: 'e.g. HDFC Home Loan',
                      counterText: "",
                      isDense: true,
                      prefixIcon: Icon(PhosphorIcons.bank(), color: AppColors.primaryColor),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Required';
                      if (v.trim().length < 2) return 'Too short';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _totalAmountController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                          maxLength: 12,
                          decoration: InputDecoration(
                            labelText: 'Total Loan',
                            counterText: "",
                            isDense: true,
                            prefixIcon: Icon(PhosphorIcons.money(), color: AppColors.primaryColor),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Required';
                            final val = double.tryParse(v);
                            if (val == null || val <= 0) return 'Invalid';
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _remainingAmountController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                          maxLength: 12,
                          decoration: InputDecoration(
                            labelText: 'Remaining',
                            counterText: "",
                            isDense: true,
                            prefixIcon: Icon(PhosphorIcons.chartLineDown(), color: AppColors.primaryColor),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Required';
                            final rem = double.tryParse(v);
                            final total = double.tryParse(_totalAmountController.text);
                            if (rem == null || rem < 0) return 'Invalid';
                            if (total != null && rem > total) return 'Cannot exceed total';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _emiAmountController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                          maxLength: 12,
                          decoration: InputDecoration(
                            labelText: 'Monthly EMI',
                            counterText: "",
                            isDense: true,
                            prefixIcon: Icon(PhosphorIcons.calendar(), color: AppColors.primaryColor),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Required';
                            final emi = double.tryParse(v);
                            final total = double.tryParse(_totalAmountController.text);
                            if (emi == null || emi <= 0) return 'Invalid';
                            if (total != null && emi > total) return 'Too high';
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _interestRateController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                          maxLength: 5,
                          decoration: InputDecoration(
                            labelText: 'Interest %',
                            suffixText: '%',
                            counterText: "",
                            isDense: true,
                            prefixIcon: Icon(PhosphorIcons.percent(), color: AppColors.primaryColor),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Required';
                            final rate = double.tryParse(v);
                            if (rate == null || rate < 0 || rate > 100) return '0-100%';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final picked = await showOptionPickerSheet<String>(
                              context: context,
                              title: 'Category',
                              options: loanCategories,
                              selected: _category,
                              labelBuilder: (c) => c,
                            );
                            if (picked != null) setState(() => _category = picked);
                          },
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'Category',
                              isDense: true,
                              prefixIcon: Icon(PhosphorIcons.tag(), color: AppColors.primaryColor),
                              suffixIcon: Icon(PhosphorIcons.caretDown(), size: 16, color: AppColors.textMuted),
                            ),
                            child: Text(_category, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final picked = await showOptionPickerSheet<int>(
                              context: context,
                              title: 'Payment Day',
                              options: List.generate(28, (index) => index + 1),
                              selected: _nextPaymentDay,
                              labelBuilder: (d) => 'Day $d',
                            );
                            if (picked != null) setState(() => _nextPaymentDay = picked);
                          },
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'Payment Day',
                              isDense: true,
                              prefixIcon: Icon(PhosphorIcons.calendar(), color: AppColors.primaryColor),
                              suffixIcon: Icon(PhosphorIcons.caretDown(), size: 16, color: AppColors.textMuted),
                            ),
                            child: Text('Day $_nextPaymentDay', overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  ElevatedButton(
                    onPressed: _loading ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryColor,
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: _loading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text('Save Loan Details', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                  if (widget.loan != null && RbacHelper.canDeleteLoans(perms)) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _loading ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        minimumSize: const Size(double.infinity, 50),
                      ),
                      icon: Icon(PhosphorIcons.trash()),
                      label: const Text('Delete Loan', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Loan?'),
        content: const Text('This will permanently remove this loan and its tracking history. This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() => _loading = true);
      try {
        final user = ref.read(currentUserProvider);
        final workspaceId = ref.read(activeWorkspaceProvider) ?? user?.uid;
        
        await ref.read(firestoreServiceProvider).loans.doc(widget.loan!.id).delete();
        
        if (user != null && workspaceId != null) {
          await ref.read(firestoreServiceProvider).recordLog(
            workspaceId: workspaceId,
            userId: user.uid,
            userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
            action: 'deleted',
            entityType: 'loan',
            entityName: widget.loan!.name,
          );
        }
        
        if (mounted) Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(ErrorHandler.userFriendlyError(e)), backgroundColor: AppColors.danger),
          );
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
  }
}
