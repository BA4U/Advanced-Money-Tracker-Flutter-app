import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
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
import '../models/recurring_transaction.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/utils/currency_icon.dart';
import '../../../core/widgets/option_picker_sheet.dart';

class RecurringModal extends ConsumerStatefulWidget {
  final RecurringTransaction? item;
  const RecurringModal({super.key, this.item});

  @override
  ConsumerState<RecurringModal> createState() => _RecurringModalState();
}

class _RecurringModalState extends ConsumerState<RecurringModal> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _amountController;
  late TextEditingController _descController;
  late String _category;
  late String _type;
  late String _frequency;
  late DateTime _startDate;
  late bool _active;
  bool _loading = false;

  final List<String> _frequencies = ['daily', 'weekly', 'monthly', 'yearly'];

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(text: widget.item?.amount.toString() ?? '');
    _descController = TextEditingController(text: widget.item?.description ?? '');
    _category = widget.item?.category ?? 'General';
    _type = widget.item?.type ?? 'expense';
    _frequency = widget.item?.frequency ?? 'monthly';
    _active = widget.item?.active ?? true;
    _startDate = widget.item != null
        ? DateTime.fromMillisecondsSinceEpoch(widget.item!.nextDueDate)
        : DateTime.now();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    final recurring = RecurringTransaction(
      id: widget.item?.id,
      userId: user.uid,
      workspaceId: workspaceId,
      amount: double.parse(_amountController.text),
      category: _category,
      description: _descController.text,
      frequency: _frequency,
      type: _type,
      startDate: widget.item?.startDate ?? _startDate.millisecondsSinceEpoch,
      nextDueDate: _startDate.millisecondsSinceEpoch,
      active: _active,
      lastProcessed: widget.item?.lastProcessed ?? 0,
    );

    try {
      final firestore = ref.read(firestoreServiceProvider);
      final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

      if (widget.item == null) {
        final saveFuture = firestore.recurring.add(recurring.toMap());
        if (isOffline) {
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          try {
            await saveFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Recurring save: server ack pending, local write committed.');
          }
        }
        
        unawaited(firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'created',
          entityType: 'scheduled',
          entityName: _descController.text.isNotEmpty ? _descController.text : _category,
          details: {'amount': recurring.amount, 'frequency': _frequency, 'type': _type},
        ).catchError((e) => debugPrint('Log error: $e')));
      } else {
        final updateFuture = firestore.recurring.doc(recurring.id).update(recurring.toMap());
        if (isOffline) {
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          try {
            await updateFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Recurring update: server ack pending, local write committed.');
          }
        }
        
        unawaited(firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'updated',
          entityType: 'scheduled',
          entityName: _descController.text.isNotEmpty ? _descController.text : _category,
          details: {'amount': recurring.amount, 'frequency': _frequency},
        ).catchError((e) => debugPrint('Log error: $e')));
      }
      
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isOffline
                ? 'Scheduled transaction saved locally. Will sync when online.'
                : (widget.item == null ? '🎉 Scheduled transaction added!' : '✅ Scheduled transaction updated!')),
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
          content: Text('Scheduled item saved locally. Will sync when online.'),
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
          final scheduledCategories = allCategories
              .where((c) => c.transactionType == 'scheduled')
              .map((c) => c.name)
              .toList();

          if (scheduledCategories.isEmpty) {
            scheduledCategories.add('General');
          }

          if (!scheduledCategories.contains(_category)) {
            _category = scheduledCategories.first;
          }

          final currencyAsync = ref.watch(userCurrencyProvider);

          return SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(widget.item == null ? 'Add Recurring' : 'Edit Recurring',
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
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      _TypeBtn(
                        label: 'Expense',
                        isSelected: _type == 'expense',
                        onTap: () => setState(() => _type = 'expense'),
                        color: AppColors.expense,
                      ),
                      const SizedBox(width: 12),
                      _TypeBtn(
                        label: 'Income',
                        isSelected: _type == 'income',
                        onTap: () => setState(() => _type = 'income'),
                        color: AppColors.income,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                    maxLength: 12,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.textMain),
                    decoration: InputDecoration(
                      labelText: 'Amount',
                      counterText: "",
                      isDense: true,
                      prefixIcon: currencyAsync.when(
                        data: (c) => Icon(currencyIcon(c), color: AppColors.primaryColor),
                        loading: () => const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                        error: (_, __) => Icon(PhosphorIcons.currencyDollar(), color: AppColors.primaryColor),
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.isEmpty) return 'Required';
                      if (double.tryParse(v) == null) return 'Invalid amount';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    onTap: () async {
                      final picked = await showOptionPickerSheet<String>(
                        context: context,
                        title: 'Frequency',
                        options: _frequencies,
                        selected: _frequency,
                        labelBuilder: (f) => f.toUpperCase(),
                      );
                      if (picked != null) setState(() => _frequency = picked);
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Frequency',
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.repeat(), color: AppColors.primaryColor),
                        suffixIcon: Icon(PhosphorIcons.caretDown(), size: 16, color: AppColors.textMuted),
                      ),
                      child: Text(_frequency.toUpperCase(), overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    onTap: () async {
                      final picked = await showOptionPickerSheet<String>(
                        context: context,
                        title: 'Category',
                        options: scheduledCategories,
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
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _descController,
                    maxLength: 50,
                    decoration: InputDecoration(
                      labelText: 'Description',
                      counterText: "",
                      isDense: true,
                      prefixIcon: Icon(PhosphorIcons.note(), color: AppColors.primaryColor),
                    ),
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _startDate.isBefore(DateTime.now()) ? DateTime.now() : _startDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (date != null) setState(() => _startDate = date);
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Next Due Date',
                        prefixIcon: Icon(PhosphorIcons.calendar(), color: AppColors.primaryColor),
                      ),
                      child: Text(DateFormat('MMM dd, yyyy').format(_startDate)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  // --- PAUSE / ACTIVATE TOGGLE ---
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.bgDeep.withOpacity(0.5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border.withOpacity(0.1)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: (_active ? AppColors.success : AppColors.textMuted).withOpacity(0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _active ? PhosphorIcons.play(PhosphorIconsStyle.fill) : PhosphorIcons.pause(PhosphorIconsStyle.fill),
                            color: _active ? AppColors.success : AppColors.textMuted,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_active ? 'Active' : 'Paused',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.textMain)),
                              Text(_active 
                                ? 'Will be processed on next due date' 
                                : 'On hold. No transactions will be created.',
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: _active,
                          activeColor: AppColors.success,
                          onChanged: (v) => setState(() => _active = v),
                        ),
                      ],
                    ),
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
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                          )
                        : Text(widget.item == null ? 'Add Recurring' : 'Save Changes',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                  if (widget.item != null && RbacHelper.canDeleteScheduled(perms)) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _loading ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        minimumSize: const Size(double.infinity, 50),
                      ),
                      icon: Icon(PhosphorIcons.trash()),
                      label: const Text('Delete Scheduled Item', style: TextStyle(fontWeight: FontWeight.bold)),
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
        title: const Text('Delete Scheduled Item?'),
        content: const Text('This will permanently stop this recurring transaction and remove its history. This action cannot be undone.'),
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
        
        await ref.read(firestoreServiceProvider).recurring.doc(widget.item!.id).delete();
        
        if (user != null && workspaceId != null) {
          await ref.read(firestoreServiceProvider).recordLog(
            workspaceId: workspaceId,
            userId: user.uid,
            userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
            action: 'deleted',
            entityType: 'scheduled',
            entityName: widget.item!.description.isNotEmpty ? widget.item!.description : widget.item!.category,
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

class _TypeBtn extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color color;

  const _TypeBtn({required this.label, required this.isSelected, required this.onTap, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? color.withOpacity(0.1) : Colors.transparent,
            border: Border.all(color: isSelected ? color : AppColors.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: Text(label,
                style: TextStyle(
                  color: isSelected ? color : AppColors.textMuted,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                )),
          ),
        ),
      ),
    );
  }
}
