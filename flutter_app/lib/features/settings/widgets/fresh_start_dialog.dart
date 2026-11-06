import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/cache_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/utils/formatters.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../dashboard/screens/dashboard_screen.dart';
import '../../transactions/models/transaction.dart' as app;

enum FreshStartTimeframe {
  allTime,
  thisMonth,
  past30Days,
  custom,
}

class FreshStartDialog extends ConsumerStatefulWidget {
  const FreshStartDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const FreshStartDialog(),
    );
  }

  @override
  ConsumerState<FreshStartDialog> createState() => _FreshStartDialogState();
}

class _FreshStartDialogState extends ConsumerState<FreshStartDialog> {
  FreshStartTimeframe _timeframe = FreshStartTimeframe.allTime;
  DateTime? _customStartDate;
  DateTime? _customEndDate;

  bool _resetBalance = true;
  late final TextEditingController _targetBalanceController;

  bool _confirmed = false;
  bool _loadingPreview = false;
  bool _executing = false;

  List<app.Transaction> _previewTransactions = [];
  double _previewIncome = 0;
  double _previewExpense = 0;

  @override
  void initState() {
    super.initState();
    _targetBalanceController = TextEditingController(text: '0');
    _calculateDefaultDates();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPreview());
  }

  @override
  void dispose() {
    _targetBalanceController.dispose();
    super.dispose();
  }

  void _calculateDefaultDates() {
    final now = DateTime.now();
    switch (_timeframe) {
      case FreshStartTimeframe.allTime:
        _customStartDate = null;
        _customEndDate = null;
        break;
      case FreshStartTimeframe.thisMonth:
        _customStartDate = DateTime(now.year, now.month, 1);
        _customEndDate = now;
        break;
      case FreshStartTimeframe.past30Days:
        _customStartDate = now.subtract(const Duration(days: 30));
        _customEndDate = now;
        break;
      case FreshStartTimeframe.custom:
        _customStartDate ??= now.subtract(const Duration(days: 7));
        _customEndDate ??= now;
        break;
    }
  }

  Future<void> _loadPreview() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    setState(() => _loadingPreview = true);
    try {
      final txs = await ref
          .read(firestoreServiceProvider)
          .getEligibleFreshStartTransactions(
            workspaceId,
            startDate: _customStartDate,
            endDate: _customEndDate,
          );

      double inc = 0;
      double exp = 0;
      for (final t in txs) {
        if (t.type == 'income') {
          inc += t.amount;
        } else {
          exp += t.amount;
        }
      }

      if (mounted) {
        setState(() {
          _previewTransactions = txs;
          _previewIncome = inc;
          _previewExpense = exp;
          _loadingPreview = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadingPreview = false);
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(
        start: _customStartDate ?? now.subtract(const Duration(days: 14)),
        end: _customEndDate ?? now,
      ),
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

    if (picked != null) {
      setState(() {
        _timeframe = FreshStartTimeframe.custom;
        _customStartDate = picked.start;
        _customEndDate = DateTime(
            picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
      });
      _loadPreview();
    }
  }

  Future<void> _execute() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    final perms = ref.read(workspacePermissionsProvider);
    final wsAsync = ref.read(workspaceProvider);
    final canReset =
        RbacHelper.canResetWorkspace(perms, wsAsync.activeWorkspace, user.uid);

    if (!canReset) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Only Workspace Owner or Admin can execute Fresh Start.')),
      );
      return;
    }

    setState(() => _executing = true);

    try {
      double? target;
      if (_resetBalance) {
        target = double.tryParse(_targetBalanceController.text.trim()) ?? 0.0;
      }

      await ref.read(firestoreServiceProvider).executeFreshStart(
            workspaceId: workspaceId,
            userId: user.uid,
            userName:
                user.displayName ?? user.email?.split('@').first ?? 'User',
            transactionsToDelete: _previewTransactions,
            targetBalance: target,
            deleteReceiptImages: true,
          );

      // Invalidate local caches to immediately reflect on UI
      try {
        final cache = ref.read(cacheServiceProvider);
        await cache.remove('dash_tx_$workspaceId');
        await cache.remove('dash_ws_$workspaceId');
        await cache.remove('dash_profile_${user.uid}');
      } catch (_) {}

      // Refresh Riverpod streams so Dashboard & Transactions update in real time
      ref.invalidate(transactionsStreamProvider(workspaceId));
      ref.invalidate(activeWorkspaceStreamProvider(workspaceId));
      ref.invalidate(dashboardDataStreamProvider(user.uid));
      ref.invalidate(workspaceProvider);

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Fresh Start complete: ${_previewTransactions.length} transactions removed' +
                  (target != null
                      ? ', balance reset to ${Formatters.number(target)}'
                      : ''),
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Fresh Start failed: $e'),
              backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _executing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final perms = ref.watch(workspacePermissionsProvider);
    final wsAsync = ref.watch(workspaceProvider);
    final canReset =
        RbacHelper.canResetWorkspace(perms, wsAsync.activeWorkspace, user?.uid);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppColors.border.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(PhosphorIcons.arrowsCounterClockwise(),
                      color: AppColors.primaryColor, size: 22),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fresh Start & Reset Balance',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMain,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Clear transactions and reset total balance to zero',
                        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(PhosphorIcons.x(), color: AppColors.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Protected data banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.green.withOpacity(0.2)),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIcons.shieldCheck(),
                      color: Colors.green, size: 18),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Your Goals, Loans, and Debts are safely preserved.',
                      style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMain,
                          fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Timeframe Selector Chips
            const Text(
              'WHAT TO CLEAR',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.textMuted,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildTimeframeChip('All Time (Recommended)', FreshStartTimeframe.allTime),
                _buildTimeframeChip('This Month', FreshStartTimeframe.thisMonth),
                _buildTimeframeChip('Past 30 Days', FreshStartTimeframe.past30Days),
                ActionChip(
                  avatar: Icon(PhosphorIcons.calendar(),
                      size: 13, color: AppColors.primaryColor),
                  label: Text(_timeframe == FreshStartTimeframe.custom &&
                          _customStartDate != null
                      ? '${DateFormat('dd MMM').format(_customStartDate!)} - ${DateFormat('dd MMM').format(_customEndDate!)}'
                      : 'Custom Range'),
                  backgroundColor: _timeframe == FreshStartTimeframe.custom
                      ? AppColors.primaryColor.withOpacity(0.2)
                      : AppColors.bgDeep,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _timeframe == FreshStartTimeframe.custom
                        ? AppColors.primaryColor
                        : AppColors.textMain,
                  ),
                  onPressed: _pickCustomRange,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Live Preview Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.bgDeep,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border.withOpacity(0.15)),
              ),
              child: _loadingPreview
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_previewTransactions.length} Transactions to clear',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textMain,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Income: ${Formatters.number(_previewIncome)} · Expense: ${Formatters.number(_previewExpense)}',
                              style: const TextStyle(
                                  fontSize: 11, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                        if (_previewTransactions.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.danger.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '-${_previewTransactions.length}',
                              style: const TextStyle(
                                color: AppColors.danger,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),

            // Target Balance Input
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.bgDeep,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border.withOpacity(0.15)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Target Total Balance',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textMain),
                      ),
                      Switch(
                        value: _resetBalance,
                        onChanged: (v) => setState(() => _resetBalance = v),
                        activeColor: AppColors.primaryColor,
                      ),
                    ],
                  ),
                  if (_resetBalance) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _targetBalanceController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMain),
                      decoration: InputDecoration(
                        labelText: 'New Balance',
                        hintText: '0',
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.currencyDollar(),
                            color: AppColors.primaryColor, size: 18),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Confirmation Checkbox
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _confirmed,
              onChanged: (v) => setState(() => _confirmed = v ?? false),
              title: const Text(
                'I confirm I want to clear these transactions and reset balance.',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMain),
              ),
            ),
            const SizedBox(height: 14),

            // Action Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: (_confirmed && !_executing && canReset)
                    ? _execute
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.danger.withOpacity(0.3),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: _executing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(canReset
                              ? PhosphorIcons.trash()
                              : PhosphorIcons.lock(),
                              size: 18),
                          const SizedBox(width: 8),
                          Text(
                            canReset
                                ? 'Reset Balance & Transactions'
                                : 'Owner/Admin Access Only',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeframeChip(String label, FreshStartTimeframe tf) {
    final selected = _timeframe == tf;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: AppColors.primaryColor.withOpacity(0.2),
      backgroundColor: AppColors.bgDeep,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: selected ? AppColors.primaryColor : AppColors.textMain,
      ),
      onSelected: (val) {
        if (val) {
          setState(() {
            _timeframe = tf;
            _calculateDefaultDates();
          });
          _loadPreview();
        }
      },
    );
  }
}
