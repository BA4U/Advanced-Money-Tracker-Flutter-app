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
import '../models/goal.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../transactions/providers/category_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/utils/currency_icon.dart';
import '../../../core/widgets/option_picker_sheet.dart';

import 'package:intl/intl.dart';

class GoalModal extends ConsumerStatefulWidget {
  final Goal? goal;
  const GoalModal({super.key, this.goal});

  @override
  ConsumerState<GoalModal> createState() => _GoalModalState();
}

class _GoalModalState extends ConsumerState<GoalModal> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _targetAmountController;
  late TextEditingController _currentSavedController;
  late DateTime _targetDate;
  late String _category;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.goal?.name ?? '');
    _targetAmountController = TextEditingController(
      text: widget.goal != null ? (widget.goal!.targetAmount % 1 == 0 ? widget.goal!.targetAmount.toInt().toString() : widget.goal!.targetAmount.toString()) : '',
    );
    _currentSavedController = TextEditingController(
      text: widget.goal != null ? (widget.goal!.currentSaved % 1 == 0 ? widget.goal!.currentSaved.toInt().toString() : widget.goal!.currentSaved.toString()) : '0',
    );
    final now = DateTime.now();
    _targetDate = widget.goal != null
        ? DateTime.fromMillisecondsSinceEpoch(widget.goal!.targetDate)
        : DateTime(now.year, now.month + 1, now.day);
    _category = widget.goal?.category ?? 'general';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _targetAmountController.dispose();
    _currentSavedController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppColors.primaryColor,
            onPrimary: Colors.white,
            surface: AppColors.surface,
            onSurface: AppColors.textMain,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _targetDate = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    final goal = Goal(
      id: widget.goal?.id,
      userId: user.uid,
      workspaceId: workspaceId,
      name: _nameController.text.trim(),
      targetAmount: double.parse(_targetAmountController.text),
      currentSaved: double.parse(_currentSavedController.text),
      category: _category,
      targetDate: _targetDate.millisecondsSinceEpoch,
      createdAt: widget.goal?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
    );

    try {
      final firestore = ref.read(firestoreServiceProvider);
      final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

      if (widget.goal == null) {
        final saveFuture = firestore.goals.add(goal.toMap());
        if (isOffline) {
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          try {
            await saveFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Goal save: server ack pending, local write committed.');
          }
        }
        
        // Schedule Notification (non-blocking)
        ref.read(localNotificationServiceProvider).scheduleGoalReminder(
          goalId: 'offline_temp_${DateTime.now().millisecondsSinceEpoch}',
          goalName: goal.name,
          monthlyTarget: goal.monthlyRequired,
        );

        // Log activity non-blocking
        unawaited(firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'created',
          entityType: 'goal',
          entityName: goal.name,
          details: {'targetAmount': goal.targetAmount, 'currentSaved': goal.currentSaved},
        ).catchError((e) => debugPrint('Log error: $e')));
      } else {
        final updateFuture = firestore.goals.doc(goal.id).update(goal.toMap());
        if (isOffline) {
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          try {
            await updateFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Goal update: server ack pending, local write committed.');
          }
        }
        
        // Re-schedule Notification
        ref.read(localNotificationServiceProvider).scheduleGoalReminder(
          goalId: goal.id!,
          goalName: goal.name,
          monthlyTarget: goal.monthlyRequired,
        );

        // Log activity non-blocking
        unawaited(firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'updated',
          entityType: 'goal',
          entityName: goal.name,
          details: {'targetAmount': goal.targetAmount, 'currentSaved': goal.currentSaved},
        ).catchError((e) => debugPrint('Log error: $e')));
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isOffline
                ? 'Goal saved locally. Will sync when online.'
                : (widget.goal == null ? '🎉 Goal created!' : '✅ Goal updated!')),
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
          final goalCategories = allCategories
              .where((c) => c.transactionType == 'goal')
              .map((c) => c.name)
              .toSet() // Remove duplicates
              .toList();
          
          if (goalCategories.isEmpty) {
            goalCategories.add('General');
          }

          if (!goalCategories.contains(_category)) {
            goalCategories.add(_category);
          }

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
                        child: Text(widget.goal == null ? 'Set New Goal' : 'Edit Goal',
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
                    maxLength: 25,
                    keyboardType: TextInputType.name,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z\s]'))],
                    decoration: InputDecoration(
                      labelText: 'Goal Name',
                      counterText: "",
                      isDense: true,
                      prefixIcon: Icon(PhosphorIcons.flag(), color: AppColors.primaryColor),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Required';
                      if (v.trim().length < 2) return 'Too short';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    onTap: _selectDate,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Target Date',
                        labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.calendarBlank(),
                            color: AppColors.primaryColor),
                      ),
                      child: Text(
                        DateFormat('dd MMMM yyyy').format(_targetDate),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _targetAmountController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                          maxLength: 12,
                          decoration: InputDecoration(
                            labelText: 'Target Amount',
                            hintText: '1000',
                            counterText: "",
                            isDense: true,
                            prefixIcon: ref.watch(userCurrencyProvider).when(
                              data: (c) => Icon(currencyIcon(c), color: AppColors.primaryColor),
                              loading: () => const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                              error: (_, __) => Icon(PhosphorIcons.currencyDollar(), color: AppColors.primaryColor),
                            ),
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
                          controller: _currentSavedController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
                          maxLength: 12,
                          decoration: InputDecoration(
                            labelText: 'Already Saved',
                            hintText: '0.00',
                            counterText: "",
                            isDense: true,
                            prefixIcon: ref.watch(userCurrencyProvider).when(
                              data: (c) => Icon(currencyIcon(c), color: AppColors.primaryColor),
                              loading: () => const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                              error: (_, __) => Icon(PhosphorIcons.currencyDollar(), color: AppColors.primaryColor),
                            ),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Required';
                            final saved = double.tryParse(v);
                            final target = double.tryParse(_targetAmountController.text);
                            if (saved == null || saved < 0) return 'Invalid';
                            if (target != null && saved > target) return 'Cannot exceed target';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    onTap: () async {
                      final picked = await showOptionPickerSheet<String>(
                        context: context,
                        title: 'Category',
                        options: goalCategories,
                        selected: _category,
                        labelBuilder: (c) => c.toUpperCase(),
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
                      child: Text(_category.toUpperCase(), overflow: TextOverflow.ellipsis),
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
                        : const Text('Save Goal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                  if (widget.goal != null && RbacHelper.canDeleteGoals(perms)) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _loading ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        minimumSize: const Size(double.infinity, 50),
                      ),
                      icon: Icon(PhosphorIcons.trash()),
                      label: const Text('Delete Goal', style: TextStyle(fontWeight: FontWeight.bold)),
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

  void _handleOfflineSave(BuildContext context) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Goal saved locally. Will sync when online.'),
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
        title: const Text('Delete Goal?'),
        content: const Text('This action cannot be undone.'),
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
        
        await ref.read(firestoreServiceProvider).goals.doc(widget.goal!.id).delete();
        
        if (user != null && workspaceId != null) {
          await ref.read(firestoreServiceProvider).recordLog(
            workspaceId: workspaceId,
            userId: user.uid,
            userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
            action: 'deleted',
            entityType: 'goal',
            entityName: widget.goal!.name,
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
