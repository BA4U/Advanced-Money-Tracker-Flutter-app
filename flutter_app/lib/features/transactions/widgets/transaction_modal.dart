import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/services/local_notification_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../models/transaction.dart';
import '../models/category_type.dart';
import '../providers/category_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class TransactionModal extends ConsumerStatefulWidget {
  final Transaction? transaction;
  const TransactionModal({super.key, this.transaction});

  @override
  ConsumerState<TransactionModal> createState() => _TransactionModalState();
}

class _TransactionModalState extends ConsumerState<TransactionModal> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _amountController;
  late TextEditingController _noteController;
  late String _category;
  late String _type;
  late DateTime _selectedDate;
  bool _isBusinessExpense = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(text: widget.transaction?.amount.toString() ?? '');
    _noteController = TextEditingController(text: widget.transaction?.note ?? '');
    _category = widget.transaction?.category ?? 'General';
    _type = widget.transaction?.type ?? 'expense';
    _isBusinessExpense = widget.transaction?.isBusinessExpense ?? false;
    _selectedDate = widget.transaction != null
        ? DateTime.fromMillisecondsSinceEpoch(widget.transaction!.date)
        : DateTime.now();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    final categories = ref.read(categoryTypesProvider).value ?? [];
    final selectedCat = categories.firstWhere((c) => c.name == _category, orElse: () => categories.firstWhere((c) => true, orElse: () => CategoryType(id: '', name: 'General', color: '#3B82F6', transactionType: 'expense', icon: 'tag')));

    final txn = Transaction(
      id: widget.transaction?.id,
      amount: double.parse(_amountController.text),
      category: _category,
      categoryType: _type == 'income' ? 'salary' : 'need',
      date: _selectedDate.millisecondsSinceEpoch,
      note: _noteController.text,
      type: _type,
      userId: workspaceId,
      icon: selectedCat.icon,
      createdBy: widget.transaction?.createdBy ?? user.uid,
      createdByName: widget.transaction?.createdByName ??
          (user.displayName ?? user.email?.split('@')[0] ?? 'User'),
      createdByRole: widget.transaction?.createdByRole ??
          ref.read(currentUserRoleProvider),
      isBusinessExpense: _isBusinessExpense,
    );

    try {
      final firestore = ref.read(firestoreServiceProvider);
      final isOffline = ref.read(isOfflineProvider).value ?? false;
      
      if (widget.transaction == null) {
        // In offline mode, Firestore.add returns a Future that only completes 
        // when the data is written to the SERVER. To avoid hanging, we don't 'await' it if offline.
        final saveFuture = firestore.transactions.add(txn.toMap());
        if (isOffline) {
          _handleOfflineSave(context);
        } else {
          await saveFuture;
        }
        
        // Trigger Free Marketing Rules Logic (non-blocking)
        firestore.processMarketingRules(
          user.uid, 
          txn.toMap(), 
          (title, body) {
            ref.read(localNotificationServiceProvider).showNotification(
              id: DateTime.now().millisecondsSinceEpoch.hashCode,
              title: title,
              body: body,
            );
          }
        );

        await firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'created',
          entityType: 'transaction',
          entityName: _category,
          details: {'amount': txn.amount, 'type': _type, 'note': _noteController.text},
        );
      } else {
        final updateFuture = ref.read(firestoreServiceProvider).transactions.doc(txn.id).update(txn.toMap());
        if (isOffline) {
          _handleOfflineSave(context);
        } else {
          await updateFuture;
        }
        
        await ref.read(firestoreServiceProvider).recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'updated',
          entityType: 'transaction',
          entityName: _category,
          details: {'amount': txn.amount, 'type': _type, 'note': _noteController.text},
        );
      }
      
      if (mounted && !isOffline) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(workspacePermissionsProvider);
    // Watch custom categories from settings
    final categoriesAsync = ref.watch(categoryTypesProvider);

    return Container(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40, height: 4,
                  decoration: BoxDecoration(color: AppColors.border.withOpacity(0.5), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(widget.transaction == null ? 'Add Transaction' : 'Edit Transaction',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textMain, letterSpacing: -0.5)),
                  Row(
                    children: [
                      if (widget.transaction != null)
                        IconButton(
                          icon: Icon(PhosphorIcons.downloadSimple(), color: AppColors.primaryColor),
                          tooltip: 'Download Receipt',
                          onPressed: () => ref.read(exportServiceProvider).generateTransactionReceipt(widget.transaction!),
                        ),
                      IconButton(
                        icon: Icon(PhosphorIcons.x(), color: AppColors.textMuted),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  _TypeButton(
                    label: 'Expense',
                    isSelected: _type == 'expense',
                    onTap: () => setState(() => _type = 'expense'),
                    color: AppColors.expense,
                  ),
                  const SizedBox(width: 12),
                  _TypeButton(
                    label: 'Income',
                    isSelected: _type == 'income',
                    onTap: () => setState(() => _type = 'income'),
                    color: AppColors.income,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.bgDeep,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border.withOpacity(0.2)),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isBusinessExpense ? PhosphorIcons.briefcase() : PhosphorIcons.user(),
                      color: _isBusinessExpense ? AppColors.warning : AppColors.textMuted,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isBusinessExpense ? 'Business Expense' : 'Personal Expense',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMain,
                            ),
                          ),
                          Text(
                            _isBusinessExpense
                                ? 'Tax-deductible business expense'
                                : 'Personal / non-business expense',
                            style: TextStyle(
                              fontSize: 10,
                              color: AppColors.textMuted.withOpacity(0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _isBusinessExpense,
                      onChanged: (v) => setState(() => _isBusinessExpense = v),
                      activeColor: AppColors.warning,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                maxLength: 12,
                autofocus: widget.transaction == null,
                style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: AppColors.textMain, letterSpacing: -1),
                decoration: InputDecoration(
                  hintText: '0.00',
                  counterText: "",
                  prefixIcon: Icon(PhosphorIcons.currencyInr(), color: AppColors.primaryColor, size: 28),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Required';
                  if (double.tryParse(v) == null) return 'Invalid amount';
                  return null;
                },
              ),
              const SizedBox(height: 24),
              categoriesAsync.when(
                data: (cats) {
                  // Filter categories based on transaction type (income/expense)
                  final List<String> catNames = cats
                      .where((c) => c.transactionType == _type)
                      .map((e) => e.name)
                      .toList();
                  
                  // Fallback logic
                  if (catNames.isEmpty) {
                    catNames.add('General');
                    catNames.add(_type == 'income' ? 'Salary' : 'Other');
                  }
                  
                  if (!catNames.contains(_category)) {
                    _category = catNames.first;
                  }
                  
                  return DropdownButtonFormField<String>(
                    value: _category,
                    items: catNames.map((c) => DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontWeight: FontWeight.w600)))).toList(),
                    onChanged: (v) => setState(() => _category = v!),
                    decoration: InputDecoration(
                      labelText: 'Category',
                      labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                      prefixIcon: Icon(PhosphorIcons.tag(), color: AppColors.primaryColor),
                    ),
                  );
                },
                loading: () => const LinearProgressIndicator(),
                error: (_, __) => const Text('Error loading categories'),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _noteController,
                maxLength: 100,
                decoration: InputDecoration(
                  labelText: 'Note (Optional)',
                  labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                  prefixIcon: Icon(PhosphorIcons.note(), color: AppColors.primaryColor),
                ),
              ),
              const SizedBox(height: 16),
              InkWell(
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate: _selectedDate,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                    builder: (context, child) {
                      return Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: const ColorScheme.dark(
                            primary: AppColors.primaryColor,
                            surface: AppColors.surface,
                          ),
                        ),
                        child: child!,
                      );
                    },
                  );
                  if (date != null) setState(() => _selectedDate = date);
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Date',
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                    prefixIcon: Icon(PhosphorIcons.calendar(), color: AppColors.primaryColor),
                  ),
                  child: Text(DateFormat('MMM dd, yyyy').format(_selectedDate), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 40),
              ElevatedButton(
                onPressed: _loading ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _type == 'expense' ? AppColors.expense : AppColors.income,
                  minimumSize: const Size(double.infinity, 60),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  elevation: 0,
                ),
                child: _loading
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : Text(widget.transaction == null ? 'Add Transaction' : 'Save Changes',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
              ),
              if (widget.transaction != null && RbacHelper.canDeleteTransactions(perms)) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _loading ? null : _delete,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    minimumSize: const Size(double.infinity, 50),
                  ),
                  icon: Icon(PhosphorIcons.trash()),
                  label: const Text('Delete Transaction', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _handleOfflineSave(BuildContext context) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved locally. Will sync when online.'),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete Transaction?', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold)),
        content: const Text('This action cannot be undone.', style: TextStyle(color: AppColors.textMuted)),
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
        
        await ref.read(firestoreServiceProvider).transactions.doc(widget.transaction!.id).delete();
        
        if (user != null && workspaceId != null) {
          await ref.read(firestoreServiceProvider).recordLog(
            workspaceId: workspaceId,
            userId: user.uid,
            userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
            action: 'deleted',
            entityType: 'transaction',
            entityName: widget.transaction!.category,
            details: {'amount': widget.transaction!.amount},
          );
        }

        if (mounted) Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error deleting: $e'), backgroundColor: AppColors.danger),
          );
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
  }
}

class _TypeButton extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color color;

  const _TypeButton({required this.label, required this.isSelected, required this.onTap, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: isSelected ? color.withOpacity(0.1) : Colors.transparent,
            border: Border.all(color: isSelected ? color.withOpacity(0.5) : AppColors.border.withOpacity(0.3), width: 1.5),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Center(
            child: Text(label,
                style: TextStyle(
                  color: isSelected ? color : AppColors.textMuted,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                )),
          ),
        ),
      ),
    );
  }
}
