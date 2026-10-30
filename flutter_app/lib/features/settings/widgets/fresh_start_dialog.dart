import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/utils/formatters.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../transactions/models/transaction.dart' as app;

enum FreshStartTimeframe {
  past14Days,
  lastMonth,
  past30Days,
  allTime,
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
  FreshStartTimeframe _timeframe = FreshStartTimeframe.lastMonth;
  DateTime? _customStartDate;
  DateTime? _customEndDate;

  bool _resetBalance = true;
  late final TextEditingController _targetBalanceController;

  bool _deleteReceiptImages = true;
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
      case FreshStartTimeframe.past14Days:
        _customStartDate = now.subtract(const Duration(days: 14));
        _customEndDate = now;
        break;
      case FreshStartTimeframe.lastMonth:
        // First to last day of previous month
        final firstOfThisMonth = DateTime(now.year, now.month, 1);
        _customEndDate = firstOfThisMonth.subtract(const Duration(milliseconds: 1));
        _customStartDate = DateTime(_customEndDate!.year, _customEndDate!.month, 1);
        break;
      case FreshStartTimeframe.past30Days:
        _customStartDate = now.subtract(const Duration(days: 30));
        _customEndDate = now;
        break;
      case FreshStartTimeframe.allTime:
        _customStartDate = null;
        _customEndDate = null;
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
      final txs = await ref.read(firestoreServiceProvider).getEligibleFreshStartTransactions(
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

  Future<void> _downloadBackup() async {
    if (_previewTransactions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No transactions to backup.')),
      );
      return;
    }
    try {
      await ref.read(exportServiceProvider).exportToCsv(_previewTransactions);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup exported (${_previewTransactions.length} transactions)'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e'), backgroundColor: AppColors.danger),
        );
      }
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
        _customEndDate = DateTime(picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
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
    final canReset = RbacHelper.canResetWorkspace(perms, wsAsync.workspace, user.uid);

    if (!canReset) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Only Workspace Owner or Admin can execute Fresh Start.')),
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
            userName: user.displayName ?? user.email?.split('@').first ?? 'User',
            transactionsToDelete: _previewTransactions,
            targetBalance: target,
            deleteReceiptImages: _deleteReceiptImages,
          );

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Fresh Start complete: ${_previewTransactions.length} transactions removed' +
                  (target != null ? ', balance set to ${Formatters.number(target)}' : ''),
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _executing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fresh Start failed: $e'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final perms = ref.watch(workspacePermissionsProvider);
    final wsAsync = ref.watch(workspaceProvider);
    final canReset = RbacHelper.canResetWorkspace(perms, wsAsync.workspace, user?.uid);

    final currentBalance = (wsAsync.workspace != null
        ? (wsAsync.workspace!.members[user?.uid]?.role != null
            ? (wsAsync.workspace!.totalBalance)
            : 0.0)
        : 0.0);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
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
                  child: Icon(PhosphorIcons.sparkle(), color: AppColors.primaryColor, size: 24),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fresh Start & Reset Balance',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMain,
                        ),
                      ),
                      Text(
                        'Clear past transactions & reset your balance',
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

            // Protected data guarantee banner
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.green.withOpacity(0.2)),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIcons.shieldCheck(), color: Colors.green, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Loans, Debts, and Savings Goals are strictly protected and will NOT be deleted.',
                      style: TextStyle(fontSize: 12, color: AppColors.textMain, height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Timeframe Selector
            const Text(
              'SELECT TIMEFRAME TO CLEAR',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.textMuted,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildTimeframeChip('Last Month', FreshStartTimeframe.lastMonth),
                _buildTimeframeChip('Past 14 Days', FreshStartTimeframe.past14Days),
                _buildTimeframeChip('Past 30 Days', FreshStartTimeframe.past30Days),
                _buildTimeframeChip('All Time', FreshStartTimeframe.allTime),
                ActionChip(
                  avatar: Icon(PhosphorIcons.calendar(), size: 14, color: AppColors.primaryColor),
                  label: Text(_timeframe == FreshStartTimeframe.custom && _customStartDate != null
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
            const SizedBox(height: 18),

            // Live Preview Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.bgDeep,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border.withOpacity(0.1)),
              ),
              child: _loadingPreview
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_previewTransactions.length} Transactions',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textMain,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Income: ${Formatters.number(_previewIncome)} · Expense: ${Formatters.number(_previewExpense)}',
                              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                        TextButton.icon(
                          onPressed: _downloadBackup,
                          icon: Icon(PhosphorIcons.downloadSimple(), size: 16),
                          label: const Text('Backup CSV', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.primaryColor,
                            backgroundColor: AppColors.primaryColor.withOpacity(0.08),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 18),

            // Balance Reset Section
            const Text(
              'TOTAL BALANCE RESET',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.textMuted,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.bgDeep,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border.withOpacity(0.1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Reset Total Balance to a specific amount',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textMain),
                    ),
                    subtitle: const Text(
                      'If enabled, workspace total balance will become this amount',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                    value: _resetBalance,
                    onChanged: (v) => setState(() => _resetBalance = v),
                  ),
                  if (_resetBalance) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _targetBalanceController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textMain),
                      decoration: InputDecoration(
                        labelText: 'New Target Balance',
                        hintText: '0',
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.currencyDollar(), color: AppColors.primaryColor),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Storage receipts toggle
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _deleteReceiptImages,
              onChanged: (v) => setState(() => _deleteReceiptImages = v ?? true),
              title: const Text(
                'Delete linked receipt photos from storage',
                style: TextStyle(fontSize: 12, color: AppColors.textMain),
              ),
            ),

            // Confirmation checkbox
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _confirmed,
              onChanged: (v) => setState(() => _confirmed = v ?? false),
              title: const Text(
                'I confirm I want to clear these transactions permanently',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.warning),
              ),
            ),
            const SizedBox(height: 16),

            // Action Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: (_confirmed && !_executing && canReset) ? _execute : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.danger.withOpacity(0.3),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: _executing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(canReset ? PhosphorIcons.trash() : PhosphorIcons.lock(), size: 18),
                          const SizedBox(width: 8),
                          Text(
                            canReset ? 'Apply Fresh Start' : 'Owner/Admin Access Only',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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
