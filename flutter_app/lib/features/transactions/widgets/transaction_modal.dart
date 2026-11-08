import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/in_app_review_service.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/offline_sync_service.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/services/budget_alert_service.dart';
import '../../../core/utils/formatters.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../models/transaction.dart';
import '../models/category_type.dart';
import '../providers/category_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/utils/currency_icon.dart';
import '../../../core/widgets/option_picker_sheet.dart';
import '../../../core/utils/smart_category_classifier.dart';
import '../../../core/utils/category_types.dart';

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
  String? _categoryId;
  late String _type;
  late DateTime _selectedDate;
  bool _loading = false;
  bool _userManuallySelectedCategory = false;
  String _detectedCategoryType = 'need';
  ClassificationResult? _lastClassification;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
        text: widget.transaction?.amount.toString() ?? '');
    _noteController =
        TextEditingController(text: widget.transaction?.note ?? '');
    _category = widget.transaction?.category ?? 'General';
    _categoryId = widget.transaction?.categoryId;
    _type = widget.transaction?.type ?? 'expense';
    _detectedCategoryType = widget.transaction?.categoryType ??
        (_type == 'income' ? 'salary' : 'need');
    if (widget.transaction != null) {
      _userManuallySelectedCategory = true;
    }
    _selectedDate = widget.transaction != null
        ? DateTime.fromMillisecondsSinceEpoch(widget.transaction!.date)
        : DateTime.now();

    _noteController.addListener(_onNoteChanged);
  }

  void _onNoteChanged() {
    final note = _noteController.text.trim();
    if (note.isEmpty) {
      setState(() => _lastClassification = null);
      return;
    }

    final categories = ref.read(categoryTypesProvider).valueOrNull ?? [];
    final result = SmartCategoryClassifier.classify(
      text: note,
      transactionType: _type,
      availableCategories: categories,
    );

    setState(() {
      _lastClassification = result;
      _detectedCategoryType = result.categoryType;

      if (!_userManuallySelectedCategory && result.matchedCategory != null) {
        _category = result.matchedCategory!.name;
        _categoryId = result.matchedCategory!.id;
      }
    });
  }

  @override
  void dispose() {
    _noteController.removeListener(_onNoteChanged);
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

    final categories = ref.read(categoryTypesProvider).valueOrNull ?? [];

    // ENSURE FALLBACK: If user hasn't selected a category, or list is empty, use 'General'
    final selectedCat = categories.firstWhere((c) => c.name == _category,
        orElse: () => categories.firstWhere((c) => c.transactionType == _type,
            orElse: () => CategoryType(
                id: 'temp_others',
                name: _type == 'income' ? 'Salary' : 'Other',
                color: _type == 'income' ? '#10B981' : '#64748B',
                transactionType: _type,
                icon: _type == 'income' ? 'money' : 'tag')));

    final txn = Transaction(
      id: widget.transaction?.id,
      amount: double.parse(_amountController.text),
      category: _category,
      categoryId: selectedCat.id.isNotEmpty ? selectedCat.id : _categoryId,
      categoryType: _category.toLowerCase() == 'want'
          ? 'want'
          : (_category.toLowerCase() == 'need'
              ? 'need'
              : (_detectedCategoryType.isNotEmpty
                  ? _detectedCategoryType
                  : (_type == 'income' ? 'salary' : 'need'))),
      date: _selectedDate.millisecondsSinceEpoch,
      note: _noteController.text,
      type: _type,
      userId: user.uid,
      workspaceId: workspaceId,
      icon: selectedCat.icon,
      createdBy: widget.transaction?.createdBy ?? user.uid,
      createdByName: widget.transaction?.createdByName ??
          (user.displayName ?? user.email?.split('@')[0] ?? 'User'),
      createdByRole: widget.transaction?.createdByRole ??
          ref.read(currentUserRoleProvider),
    );

    try {
      final firestore = ref.read(firestoreServiceProvider);
      final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

      if (widget.transaction == null) {
        final saveFuture = firestore.addTransaction(txn);
        if (isOffline) {
          unawaited(saveFuture);
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          // Allow up to 1 second for immediate server ack.
          // Firestore commits to local cache within milliseconds, so we never hang the UI.
          try {
            await saveFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Transaction save: server ack pending, local write committed.');
          }
        }

        // Evaluate backend-driven notification rules (non-blocking)
        firestore.evaluateNotificationRules(
          user.uid,
          txn.toMap(),
          (title, body) {
            ref.read(localNotificationServiceProvider).showNotification(
                  id: DateTime.now().millisecondsSinceEpoch.hashCode,
                  title: title,
                  body: body,
                );
          },
        );

        // Check budget thresholds for expense transactions (non-blocking)
        ref.read(budgetAlertServiceProvider).checkTransactionBudget(
              userId: user.uid,
              txData: txn.toMap(),
            );

        // Check milestone for Play Store in-app review (non-blocking, silent fallback)
        unawaited(() async {
          try {
            final prefs = await SharedPreferences.getInstance();
            final count = (prefs.getInt('user_logged_transactions_count') ?? 0) + 1;
            await prefs.setInt('user_logged_transactions_count', count);
            await InAppReviewService.checkAndRequestMilestoneReview(transactionCount: count);
          } catch (e) {
            debugPrint('[InAppReview] Milestone trigger error (handled): $e');
          }
        }());

        // Log activity non-blocking so it never delays modal dismissal
        unawaited(firestore.recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'created',
          entityType: 'transaction',
          entityName: _category,
          details: {
            'amount': txn.amount,
            'type': _type,
            'note': _noteController.text
          },
        ).catchError((e) => debugPrint('Log error: $e')));
      } else {
        final updateFuture =
            firestore.updateTransaction(widget.transaction!, txn);
        if (isOffline) {
          unawaited(updateFuture);
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
        } else {
          try {
            await updateFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Transaction update: server ack pending, local write committed.');
          }
        }

        final old = widget.transaction!;
        final changes = <String, dynamic>{};
        void diff(String field, Object? before, Object? after) {
          if (before != after) {
            changes[field] = {'before': before, 'after': after};
          }
        }

        diff('amount', old.amount, txn.amount);
        diff('category', old.category, txn.category);
        diff('type', old.type, txn.type);
        diff('note', old.note, txn.note);
        diff('date', old.date, txn.date);

        if (changes.isNotEmpty) {
          unawaited(firestore.recordLog(
            workspaceId: workspaceId,
            userId: user.uid,
            userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
            action: 'updated',
            entityType: 'transaction',
            entityName: _category,
            details: changes,
          ).catchError((e) => debugPrint('Log error: $e')));
        }
      }

      if (mounted) {
        Haptics.success();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isOffline
                  ? 'Saved locally. Will sync when online.'
                  : (widget.transaction == null
                      ? '🎉 Transaction of ${Formatters.currency(txn.amount)} added!'
                      : '✅ Transaction updated!'),
            ),
            backgroundColor: isOffline ? AppColors.warning : AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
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
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      // Save/Delete live in a fixed footer below this (not inside the
      // scroll view) so they stay reachable regardless of scroll position
      // or how much space the keyboard takes up — previously they were the
      // last items in the scrollable form, directly under the amount field
      // that auto-focuses (and opens the keyboard) for a new transaction.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                            color: AppColors.border.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                            widget.transaction == null
                                ? 'Add Transaction'
                                : 'Edit Transaction',
                            style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textMain,
                                letterSpacing: -0.5)),
                        Row(
                          children: [
                            if (widget.transaction != null)
                              SizedBox(
                                width: 48,
                                height: 48,
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: Icon(PhosphorIcons.downloadSimple(),
                                      color: AppColors.primaryColor),
                                  tooltip: 'Download Receipt',
                                  onPressed: () => ref
                                      .read(exportServiceProvider)
                                      .generateTransactionReceipt(
                                          widget.transaction!),
                                ),
                              ),
                            SizedBox(
                              width: 48,
                              height: 48,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                icon: Icon(PhosphorIcons.x(),
                                    color: AppColors.textMuted),
                                onPressed: () => Navigator.pop(context),
                              ),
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
                          onTap: () {
                            if (_type != 'expense') {
                              setState(() {
                                _type = 'expense';
                                _userManuallySelectedCategory = false;
                              });
                              _onNoteChanged();
                            }
                          },
                          color: AppColors.expense,
                        ),
                        const SizedBox(width: 12),
                        _TypeButton(
                          label: 'Income',
                          isSelected: _type == 'income',
                          onTap: () {
                            if (_type != 'income') {
                              setState(() {
                                _type = 'income';
                                _userManuallySelectedCategory = false;
                              });
                              _onNoteChanged();
                            }
                          },
                          color: AppColors.income,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _amountController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'^\d+\.?\d{0,2}'))
                      ],
                      maxLength: 12,
                      autofocus: widget.transaction == null,
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textMain,
                          letterSpacing: -1),
                      decoration: InputDecoration(
                        labelText: 'Amount',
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
                            .toSet()
                            .toList();

                        // Fallback logic
                        if (catNames.isEmpty) {
                          catNames.add('General');
                          catNames.add(_type == 'income' ? 'Salary' : 'Other');
                        }

                        if (!catNames.contains(_category)) {
                          _category = catNames.first;
                        }

                        return InkWell(
                          onTap: () async {
                            final picked = await showOptionPickerSheet<String>(
                              context: context,
                              title: 'Category',
                              options: catNames,
                              selected: _category,
                              labelBuilder: (c) => c,
                            );
                            if (picked != null) {
                              Haptics.selection();
                              setState(() {
                                _category = picked;
                                _userManuallySelectedCategory = true;
                                final catList =
                                    ref.read(categoryTypesProvider).valueOrNull ??
                                        [];
                                final matched = catList
                                    .where((c) => c.name == _category)
                                    .firstOrNull;
                                _categoryId = matched?.id;
                                if (_type == 'expense') {
                                  final lower = picked.toLowerCase();
                                  if (lower.contains('invest') || lower.contains('stock') || lower.contains('sip') || lower.contains('fund')) {
                                    _detectedCategoryType = 'investment';
                                  } else if (lower.contains('want') || lower.contains('fun') || lower.contains('leisure') || lower.contains('entertainment') || lower.contains('dining') || lower.contains('shopping')) {
                                    _detectedCategoryType = 'want';
                                  } else if (lower.contains('save') || lower.contains('saving')) {
                                    _detectedCategoryType = 'savings';
                                  } else {
                                    _detectedCategoryType = 'need';
                                  }
                                }
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'Category',
                              labelStyle:
                                  const TextStyle(fontWeight: FontWeight.bold),
                              isDense: true,
                              prefixIcon: Icon(PhosphorIcons.tag(),
                                  color: AppColors.primaryColor),
                              suffixIcon: Icon(PhosphorIcons.caretDown(),
                                  size: 16, color: AppColors.textMuted),
                            ),
                            child: Text(
                              _category,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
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
                        labelText: 'Note',
                        labelStyle:
                            const TextStyle(fontWeight: FontWeight.bold),
                        hintText: 'e.g. Food, Petrol, Rent',
                        counterText: "",
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.note(),
                            color: AppColors.primaryColor),
                        suffix: ValueListenableBuilder(
                          valueListenable: _noteController,
                          builder: (context, value, _) => Text(
                            '${value.text.length}/100',
                            style: const TextStyle(
                                fontSize: 10.5, color: AppColors.textMuted),
                          ),
                        ),
                      ),
                    ),
                    if (_lastClassification != null &&
                        _noteController.text.trim().isNotEmpty)
                      _buildSmartCategorySuggestion(),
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
                          labelStyle:
                              const TextStyle(fontWeight: FontWeight.bold),
                          isDense: true,
                          prefixIcon: Icon(PhosphorIcons.calendar(),
                              color: AppColors.primaryColor),
                        ),
                        child: Text(
                            DateFormat('MMM dd, yyyy').format(_selectedDate),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _loading ? null : _save,
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  _type == 'expense' ? AppColors.expense : AppColors.income,
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              elevation: 0,
            ),
            child: _loading
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2))
                : Text(
                    widget.transaction == null
                        ? 'Add Transaction'
                        : 'Save Changes',
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5)),
          ),
          if (widget.transaction != null &&
              RbacHelper.canDeleteTransactions(perms)) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _loading ? null : _delete,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.danger,
                minimumSize: const Size(double.infinity, 56),
              ),
              icon: Icon(PhosphorIcons.trash()),
              label: const Text('Delete Transaction',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete Transaction?',
            style: TextStyle(
                color: AppColors.textMain, fontWeight: FontWeight.bold)),
        content: const Text('This action cannot be undone.',
            style: TextStyle(color: AppColors.textMuted)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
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
        final firestore = ref.read(firestoreServiceProvider);
        final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

        final delFuture = firestore.deleteTransaction(widget.transaction!);
        if (isOffline) {
          unawaited(ref.read(offlineSyncServiceProvider).markPending());
          unawaited(delFuture);
        } else {
          try {
            await delFuture.timeout(const Duration(milliseconds: 1000));
          } on TimeoutException {
            debugPrint('Delete transaction: local deleted, server sync pending.');
          }
        }

        if (workspaceId != null && user != null) {
          unawaited(firestore.recordLog(
            workspaceId: workspaceId,
            userId: user.uid,
            userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
            action: 'deleted',
            entityType: 'transaction',
            entityName: widget.transaction!.category,
            details: {'amount': widget.transaction!.amount},
          ).catchError((e) => debugPrint('Log error: $e')));
        }

        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isOffline
                  ? 'Delete saved locally. Will sync when online.'
                  : 'Transaction deleted'),
              backgroundColor: isOffline ? AppColors.warning : AppColors.success,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(ErrorHandler.userFriendlyError(e)),
                backgroundColor: AppColors.danger),
          );
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
  }

  Widget _buildSmartCategorySuggestion() {
    final result = _lastClassification!;
    final typeLabel = CategoryTypes.getLabel(result.categoryType);
    final colorHex = CategoryTypes.getColor(result.categoryType);
    final typeColor = Color(int.parse(colorHex.replaceAll('#', '0xFF')));

    final isMatchingCurrent = result.matchedCategory != null &&
        result.matchedCategory!.name == _category;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: typeColor.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: typeColor.withOpacity(0.25), width: 1),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.sparkle(PhosphorIconsStyle.fill),
              color: typeColor, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(fontSize: 12, color: AppColors.textMain),
                children: [
                  const TextSpan(
                    text: 'Smart Match: ',
                    style: TextStyle(
                        fontWeight: FontWeight.w600, color: AppColors.textMuted),
                  ),
                  TextSpan(
                    text: typeLabel,
                    style: TextStyle(
                        fontWeight: FontWeight.w900, color: typeColor),
                  ),
                  if (result.matchedCategory != null) ...[
                    const TextSpan(text: ' • '),
                    TextSpan(
                      text: result.matchedCategory!.name,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!isMatchingCurrent && result.matchedCategory != null)
            GestureDetector(
              onTap: () {
                setState(() {
                  _category = result.matchedCategory!.name;
                  _categoryId = result.matchedCategory!.id;
                  _detectedCategoryType = result.categoryType;
                  _userManuallySelectedCategory = false;
                });
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: typeColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Apply',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TypeButton extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color color;

  const _TypeButton(
      {required this.label,
      required this.isSelected,
      required this.onTap,
      required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 52, // explicit height for consistency with the
          // Save/Delete buttons below, instead of being purely font-driven
          decoration: BoxDecoration(
            color: isSelected ? color.withOpacity(0.1) : Colors.transparent,
            border: Border.all(
                color: isSelected
                    ? color.withOpacity(0.5)
                    : AppColors.border.withOpacity(0.3),
                width: 1.5),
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
