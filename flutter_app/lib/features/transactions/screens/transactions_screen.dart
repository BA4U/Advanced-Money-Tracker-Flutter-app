import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as cf;
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/cache_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/services/offline_sync_service.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../models/transaction.dart';
import '../widgets/transaction_modal.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../../core/utils/l10n_ext.dart';
import '../../../core/utils/category_types.dart';

final transactionsLimitProvider = StateProvider<int>((ref) => 20);

final transactionsProvider = StreamProvider.family<List<Transaction>, String>((ref, userId) {
  final firestore = ref.read(firestoreServiceProvider);
  final cache = ref.read(cacheServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  final limit = ref.watch(transactionsLimitProvider);

  return _transactionsWithCache(firestore, cache, activeWorkspaceId, limit);
});

Stream<List<Transaction>> _transactionsWithCache(FirestoreService firestore, CacheService cache, String workspaceId, int limit) async* {
  // Load from cache first for instant display
  final cachedJson = await cache.getJson<List<dynamic>>('tx_$workspaceId');
  if (cachedJson != null && cachedJson.isNotEmpty) {
    final txs = cachedJson.map((j) {
      final map = Map<String, dynamic>.from(j as Map);
      final id = map.remove('id') as String? ?? '';
      return Transaction.fromMap(map, id);
    }).toList();
    // Sort in case cache isn't sorted
    txs.sort((a, b) => b.date.compareTo(a.date));
    yield txs.take(limit).toList();
  }

  // Then listen to Firestore for live data with limit
  // NO ORDER BY here to avoid requiring composite indexes (workspaceId, date)
  // Dashboard already works this way.
  final query = firestore.transactions.where('workspaceId', isEqualTo: workspaceId);

  try {
    await for (final snapshot in query.snapshots(includeMetadataChanges: true)) {
      final txs = snapshot.docs
          .map((doc) => Transaction.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
          .toList();

      // Sort in memory to avoid index requirements
      txs.sort((a, b) => b.date.compareTo(a.date));

      // Cache for next launch
      final cacheList = snapshot.docs.map((doc) => <String, dynamic>{
        'id': doc.id,
        ...(doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{},
      }).toList();
      unawaited(cache.putJson('tx_$workspaceId', cacheList));

      yield txs.take(limit).toList();
    }
  } catch (e) {
    debugPrint('Transactions screen stream error (handled): $e');
  }
}

final userCurrencyProvider = FutureProvider.family<String, String>((ref, userId) async {
  try {
    final firestore = ref.read(firestoreServiceProvider);
    cf.DocumentSnapshot<Map<String, dynamic>> doc;
    try {
      doc = await firestore.userDoc(userId).get().timeout(const Duration(seconds: 3));
    } catch (_) {
      doc = await firestore.userDoc(userId).get(const cf.GetOptions(source: cf.Source.cache));
    }
    if (doc.exists) {
      return doc.data()?['currency'] as String? ?? 'INR';
    }
  } catch (e) {
    debugPrint('[userCurrencyProvider] Handled currency fetch fallback: $e');
  }
  return 'INR';
});

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _typeFilter = 'all';
  String _categoryFilter = 'all';
  String _timeRangeFilter = 'all';
  DateTimeRange? _customDateRange;
  int _displayedPages = 1;
  static const int _pageSize = 20;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String _searchQuery = '';
  bool _searchExpanded = false;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(() {
      if (!_searchFocusNode.hasFocus && _searchQuery.isEmpty) {
        setState(() => _searchExpanded = false);
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const SizedBox.shrink();

    final txAsync = ref.watch(transactionsProvider(user.uid));
    final limit = ref.watch(transactionsLimitProvider);
    final currencyAsync = ref.watch(userCurrencyProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: txAsync.maybeWhen(
        error: (e, _) => Center(child: Text(ErrorHandler.userFriendlyError(e), style: const TextStyle(color: AppColors.danger))),
        data: (transactions) {
          var filtered = transactions;
          
          // 1. Filter by Type
          if (_typeFilter == 'income') {
            filtered = transactions.where((t) => t.type == 'income').toList();
          } else if (_typeFilter == 'expense') {
            filtered = transactions.where((t) => t.type == 'expense').toList();
          }

          // 2. Filter by Category
          if (_categoryFilter != 'all') {
            filtered = filtered.where((t) => t.category.toLowerCase() == _categoryFilter.toLowerCase()).toList();
          }

          // 3. Filter by Time Range
          if (_timeRangeFilter != 'all') {
            final now = DateTime.now();
            DateTime start;
            DateTime end = now;

            if (_timeRangeFilter == 'week') {
              start = now.subtract(Duration(days: now.weekday - 1));
              start = DateTime(start.year, start.month, start.day);
            } else if (_timeRangeFilter == 'month') {
              start = DateTime(now.year, now.month, 1);
            } else if (_timeRangeFilter == 'year') {
              start = DateTime(now.year, 1, 1);
            } else if (_timeRangeFilter == 'custom' && _customDateRange != null) {
              start = _customDateRange!.start;
              end = _customDateRange!.end;
            } else {
              start = DateTime(2000);
            }

            filtered = filtered.where((t) {
              final date = DateTime.fromMillisecondsSinceEpoch(t.date);
              return date.isAfter(start.subtract(const Duration(seconds: 1))) &&
                     date.isBefore(end.add(const Duration(days: 1)));
            }).toList();
          }

          // 4. Filter by search text (note or category)
          if (_searchQuery.trim().isNotEmpty) {
            final q = _searchQuery.trim().toLowerCase();
            filtered = filtered.where((t) =>
                t.note.toLowerCase().contains(q) ||
                t.category.toLowerCase().contains(q)).toList();
          }

          final currency = currencyAsync.valueOrNull ?? 'INR';

          // Build category list from actual transactions (only categories with data)
          final usedCategories = transactions.map((t) => t.category).toSet().toList()..sort();

          // Grouping transactions by date
          final Map<String, List<Transaction>> groupedTransactions = {};
          final sortedDates = <String>[];

          for (var tx in filtered) {
            final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
            final dateKey = DateTime(date.year, date.month, date.day).toIso8601String();
            if (!groupedTransactions.containsKey(dateKey)) {
              groupedTransactions[dateKey] = [];
              sortedDates.add(dateKey);
            }
            groupedTransactions[dateKey]!.add(tx);
          }

          return Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1200),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.transactionsSubtitle,
                    style: const TextStyle(fontSize: 18, color: AppColors.white, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 16),
                  _buildFilterRow(usedCategories),
                  const SizedBox(height: 24),
                  Expanded(
                    child: RefreshIndicator(
                      color: AppColors.primaryColor,
                      backgroundColor: AppColors.surface,
                      onRefresh: () async {
                        Haptics.light();
                        ref.invalidate(userCurrencyProvider);
                        ref.read(offlineSyncServiceProvider).forceSync();
                        await Future.delayed(const Duration(milliseconds: 600));
                      },
                      child: filtered.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: [
                                SizedBox(height: MediaQuery.of(context).size.height * 0.15),
                                EmptyState(message: context.l10n.noTransactionsFound),
                              ],
                            )
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 100),
                              itemCount: filtered.length >= limit
                                  ? sortedDates.length + 1
                                  : sortedDates.length,
                            itemBuilder: (context, dateIndex) {
                              // Render "Load More" at the end if we hit the limit
                              if (dateIndex == sortedDates.length) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 24),
                                  child: Center(
                                    child: OutlinedButton.icon(
                                      onPressed: () => ref.read(transactionsLimitProvider.notifier).state += 20,
                                      icon: Icon(PhosphorIcons.caretDown(), size: 18),
                                      label: const Text('Load Older Transactions',
                                        style: TextStyle(fontWeight: FontWeight.bold)),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                        side: BorderSide(color: AppColors.primaryColor.withOpacity(0.5)),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                    ),
                                  ),
                                );
                              }

                              final dateKey = sortedDates[dateIndex];
                              final dayTransactions = groupedTransactions[dateKey]!;
                               
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _DateHeader(
                                    dateKey: dateKey, 
                                    count: dayTransactions.length,
                                  ),
                                  const SizedBox(height: 12),
                                  ...dayTransactions.map((tx) => _TransactionCard(
                                    tx: tx, 
                                    currency: currency,
                                    isWeb: isWeb,
                                    onTap: RbacHelper.canEditTransactions(perms)
                                        ? () => _showEditTransaction(context, tx)
                                        : () => RbacHelper.showNoPermissionSnackbar(context),
                                  )),
                                  const SizedBox(height: 24),
                                ],
                              );
                            },
                          ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
        orElse: () => const SizedBox.shrink(),
      ),
    );
  }

  void _showEditTransaction(BuildContext context, Transaction tx) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => TransactionModal(transaction: tx),
    );
  }

  Widget _buildFilterRow(List<String> categoryNames) {
    final l10n = context.l10n;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none, // Allows shadows or slight overflows to show
      child: Row(
        children: [
          // 0. Search — same pill chrome as the dropdowns below, added to
          // the same horizontally-scrolling row so it costs zero extra
          // vertical space.
          _buildSearchField(),
          const SizedBox(width: 8),

          // 1. Type Dropdown
          _buildDropdown(
            value: _typeFilter,
            icon: PhosphorIcons.funnel(),
            items: [
              DropdownMenuItem(value: 'all', child: Text(l10n.allTypes)),
              DropdownMenuItem(value: 'expense', child: Text(l10n.expensesFilter)),
              DropdownMenuItem(value: 'income', child: Text(l10n.income)),
            ],
            onChanged: (val) => setState(() { 
              _typeFilter = val ?? 'all'; 
              ref.read(transactionsLimitProvider.notifier).state = 20;
            }),
          ),
          const SizedBox(width: 8),

          // 2. Category Dropdown
          _buildDropdown(
            value: _categoryFilter,
            icon: PhosphorIcons.tag(),
            items: [
              DropdownMenuItem(value: 'all', child: Text(l10n.allCategories)),
              ...categoryNames.map((c) => DropdownMenuItem(value: c, child: Text(c))),
            ],
            onChanged: (val) => setState(() { 
              _categoryFilter = val ?? 'all'; 
              ref.read(transactionsLimitProvider.notifier).state = 20;
            }),
          ),
          const SizedBox(width: 8),

          // 3. Time Range Dropdown
          _buildDropdown(
            value: _timeRangeFilter,
            icon: PhosphorIcons.calendar(),
            items: [
              DropdownMenuItem(value: 'all', child: Text(l10n.allTime)),
              DropdownMenuItem(value: 'week', child: Text(l10n.thisWeek)),
              DropdownMenuItem(value: 'month', child: Text(l10n.thisMonth)),
              DropdownMenuItem(value: 'year', child: Text(l10n.thisYear)),
              DropdownMenuItem(value: 'custom', child: Text(_customDateRange == null ? l10n.customRange : l10n.selectedRange)),
            ],
            onChanged: (val) async {
              if (val == 'custom') {
                await _pickDateRange();
                if (_customDateRange != null) {
                  setState(() { 
                    _timeRangeFilter = 'custom'; 
                    ref.read(transactionsLimitProvider.notifier).state = 20;
                  });
                }
              } else {
                setState(() { 
                  _timeRangeFilter = val ?? 'all'; 
                  ref.read(transactionsLimitProvider.notifier).state = 20;
                });
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    final isFocused = _searchFocusNode.hasFocus;
    // Only expand into the input pill once the user actually wants to
    // search — otherwise a plain icon button, no placeholder text or box
    // taking up space among the filter chips. Driven by explicit state
    // (not just focus) because the TextField/FocusNode aren't even in the
    // tree while collapsed — requestFocus() on an unmounted node is a
    // silent no-op, so tapping the icon has to flip this flag itself.
    final expanded = _searchExpanded || _searchQuery.isNotEmpty;

    if (!expanded) {
      return Material(
        color: AppColors.bgDeep,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => setState(() => _searchExpanded = true),
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.border.withOpacity(0.3)),
            ),
            child: Icon(PhosphorIcons.magnifyingGlass(),
                size: 16, color: AppColors.textMuted),
          ),
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 160,
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.bgDeep,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(
          color: isFocused
              ? AppColors.primaryColor
              : AppColors.border.withOpacity(0.3),
          width: isFocused ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.magnifyingGlass(),
              size: 16,
              color: isFocused ? AppColors.primaryColor : AppColors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              autofocus: true,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textMain),
              decoration: const InputDecoration(
                isDense: true,
                isCollapsed: true,
                border: InputBorder.none,
              ),
              onChanged: (v) => setState(() {
                _searchQuery = v;
                ref.read(transactionsLimitProvider.notifier).state = 20;
              }),
            ),
          ),
          InkWell(
            onTap: () => setState(() {
              _searchController.clear();
              _searchQuery = '';
              _searchFocusNode.unfocus();
            }),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(PhosphorIcons.x(), size: 14, color: AppColors.textMuted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDropdown<T>({
    required T value,
    required IconData icon,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          icon: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Icon(PhosphorIcons.caretDown(), size: 12, color: AppColors.textMuted),
          ),
          items: items,
          onChanged: onChanged,
          dropdownColor: AppColors.surface,
          isDense: true, // Makes it more compact
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textMain),
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  Future<void> _pickDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: _customDateRange,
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
    if (range != null) setState(() => _customDateRange = range);
  }
}

class _DateHeader extends StatelessWidget {
  final String dateKey;
  final int count;
  const _DateHeader({required this.dateKey, required this.count});

  String _getRelativeDate(BuildContext context, DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final d = DateTime(date.year, date.month, date.day);

    if (d == today) return context.l10n.today;
    if (d == yesterday) return context.l10n.yesterday;
    return DateFormat('EEEE, MMM dd', Localizations.localeOf(context).toString()).format(date);
  }

  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse(dateKey);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _getRelativeDate(context, date),
            style: const TextStyle(
              color: AppColors.textMain,
              fontWeight: FontWeight.w900,
              fontSize: 14,
              letterSpacing: -0.2,
            ),
          ),
          Text(
            '$count ${context.l10n.navTransactions}',
            style: TextStyle(
              color: AppColors.textMuted.withOpacity(0.8),
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _ActionBtn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border.withOpacity(0.5)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.primaryColor),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(color: AppColors.textMain, fontSize: 13, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}

class _DateRangeSelector extends StatelessWidget {
  final DateTimeRange? dateRange;
  final VoidCallback onTap;
  final VoidCallback onClear;
  const _DateRangeSelector({required this.dateRange, required this.onTap, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.bgDeep,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIcons.calendar(), size: 18, color: AppColors.primaryColor),
            const SizedBox(width: 12),
            Text(
              dateRange == null 
                  ? 'Select Date Range' 
                  : '${Formatters.dateShort(dateRange!.start.millisecondsSinceEpoch)} - ${Formatters.dateShort(dateRange!.end.millisecondsSinceEpoch)}',
              style: const TextStyle(color: AppColors.textMain, fontSize: 13, fontWeight: FontWeight.w700),
            ),
            if (dateRange != null) ...[
              const SizedBox(width: 12),
              GestureDetector(
                onTap: onClear,
                child: Icon(PhosphorIcons.xCircle(PhosphorIconsStyle.fill), size: 18, color: AppColors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData icon;
  final Color? activeColor;

  const _FilterChip({
    required this.label, 
    required this.selected, 
    required this.onTap, 
    required this.icon,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = activeColor ?? AppColors.primaryColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: selected ? Colors.white : AppColors.textMuted),
            const SizedBox(width: 8),
            Text(label,
              style: TextStyle(
                color: selected ? Colors.white : AppColors.textMuted,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                fontSize: 13,
              )),
          ],
        ),
      ),
    );
  }
}

class _TransactionCard extends StatelessWidget {
  final Transaction tx;
  final String currency;
  final bool isWeb;
  final VoidCallback? onTap;
  const _TransactionCard({required this.tx, required this.currency, required this.isWeb, this.onTap});

  IconData _getIcon(String? iconName, bool isIncome) {
    switch (iconName) {
      case 'money': return PhosphorIcons.money();
      case 'briefcase': return PhosphorIcons.briefcase();
      case 'bag': return PhosphorIcons.bag();
      case 'gameController': return PhosphorIcons.gameController();
      case 'piggyBank': return PhosphorIcons.piggyBank();
      case 'chartLineUp': return PhosphorIcons.chartLineUp();
      case 'pizza': return PhosphorIcons.pizza();
      case 'car': return PhosphorIcons.car();
      case 'house': return PhosphorIcons.house();
      case 'lightning': return PhosphorIcons.lightning();
      case 'heart': return PhosphorIcons.heart();
      case 'tag': return PhosphorIcons.tag();
      default: return isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isIncome = tx.type == 'income';
    final color = isIncome ? AppColors.income : AppColors.expense;

    if (isWeb) {
      // Table-like row for desktop: icon | title + category | creator | date | amount
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            hoverColor: AppColors.primaryColor.withOpacity(0.04),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border.withOpacity(0.2)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38, height: 38,
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(_getIcon(tx.icon, isIncome), color: color, size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          Formatters.transactionTitle(tx.note, tx.category),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.textMain, letterSpacing: -0.2),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Builder(
                          builder: (context) {
                            final catColor = CategoryTypes.resolveColor(tx.category, categoryType: tx.categoryType);
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: catColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4.5),
                                Flexible(
                                  child: Text(
                                    tx.category,
                                    style: TextStyle(
                                      color: catColor,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (tx.createdByName != null)
                    Container(
                      margin: const EdgeInsets.only(right: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.primaryColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('By ${tx.createdByName}',
                        style: const TextStyle(color: AppColors.primaryColor, fontSize: 10, fontWeight: FontWeight.w800)),
                    ),
                  SizedBox(
                    width: 80,
                    child: Text(Formatters.dateShort(tx.date),
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5, fontWeight: FontWeight.w500)),
                  ),
                  SizedBox(
                    width: 120,
                    child: Text('${isIncome ? '+' : '-'}${Formatters.currency(tx.amount, currencyCode: currency)}',
                      textAlign: TextAlign.right,
                      style: AppTheme.amountStyle(color: color, fontWeight: FontWeight.w800, fontSize: 14)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                Container(
                  width: 46, height: 46,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    _getIcon(tx.icon, isIncome),
                    color: color,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        Formatters.transactionTitle(tx.note, tx.category),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.textMain, letterSpacing: -0.2),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      Builder(
                        builder: (context) {
                          final catColor = CategoryTypes.resolveColor(tx.category, categoryType: tx.categoryType);
                          return Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: catColor.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: catColor.withOpacity(0.3),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: catColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4.5),
                                    Text(
                                      tx.category,
                                      style: TextStyle(
                                        color: catColor,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(Formatters.dateShort(tx.date),
                                  style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w500)),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Text('${isIncome ? '+' : '-'}${Formatters.currency(tx.amount, currencyCode: currency)}',
                  style: AppTheme.amountStyle(
                    color: color,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
