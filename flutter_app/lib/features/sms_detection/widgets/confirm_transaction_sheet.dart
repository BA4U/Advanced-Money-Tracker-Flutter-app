import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../transactions/models/category_type.dart';
import '../../transactions/providers/category_provider.dart';
import '../models/detected_sms_transaction.dart';
import '../utils/category_matcher.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/option_picker_sheet.dart';

/// Edits an auto-added SMS transaction's amount/type/category. Merchant name
/// and notes aren't editable here — they're set automatically from the bank
/// SMS and aren't something the user needs a text box for.
class ConfirmTransactionSheet extends ConsumerStatefulWidget {
  final DetectedSmsTransaction transaction;
  final Future<void> Function({
    required double amount,
    required CategoryType category,
    required String type,
  }) onConfirm;

  const ConfirmTransactionSheet({
    super.key,
    required this.transaction,
    required this.onConfirm,
  });

  @override
  ConsumerState<ConfirmTransactionSheet> createState() =>
      _ConfirmTransactionSheetState();
}

class _ConfirmTransactionSheetState
    extends ConsumerState<ConfirmTransactionSheet> {
  late TextEditingController _amountController;
  String _selectedType = 'expense';
  bool _saving = false;
  CategoryType? _selectedCategory;
  bool _categoryTouchedByUser = false;

  @override
  void initState() {
    super.initState();

    final initialAmount = widget.transaction.parsedAmount ?? 0.0;
    _amountController =
        TextEditingController(text: Formatters.amountInput(initialAmount));

    if (widget.transaction.matchedPattern?.contains('credit') == true) {
      _selectedType = 'income';
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  /// Only categories that exist for THIS workspace, matching the
  /// currently-selected transaction type — never an arbitrary/invented one.
  List<CategoryType> _categoriesFor(List<CategoryType> all) =>
      all.where((c) => c.transactionType == _selectedType).toList();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final categoriesAsync = ref.watch(categoryTypesProvider);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurfaceVariant.withAlpha(76),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Edit Transaction',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Detected from SMS',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _buildTypeChip('expense', Icons.arrow_upward,
                        Colors.red, 'Expense', categoriesAsync.valueOrNull),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildTypeChip('income', Icons.arrow_downward,
                        Colors.green, 'Income', categoriesAsync.valueOrNull),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _amountController,
                decoration: const InputDecoration(
                  labelText: 'Amount',
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                ],
              ),
              const SizedBox(height: 12),
              categoriesAsync.when(
                data: (all) {
                  final options = _categoriesFor(all);
                  if (!_categoryTouchedByUser) {
                    final auto = matchSuggestedCategory(
                        options, widget.transaction.suggestedCategory);
                    if (auto?.id != _selectedCategory?.id) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() => _selectedCategory = auto);
                      });
                    }
                  }
                  if (options.isEmpty) {
                    return const Text(
                      'No categories available for this type yet.',
                      style: TextStyle(color: Colors.grey),
                    );
                  }
                  return InkWell(
                    onTap: () async {
                      final picked = await showOptionPickerSheet<CategoryType>(
                        context: context,
                        title: 'Category',
                        options: options,
                        selected: _selectedCategory,
                        labelBuilder: (c) => c.name,
                      );
                      if (picked != null) {
                        setState(() {
                          _categoryTouchedByUser = true;
                          _selectedCategory = picked;
                        });
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(),
                      ),
                      child: Text(_selectedCategory?.name ?? ''),
                    ),
                  );
                },
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text('Could not load categories: $e',
                    style: const TextStyle(color: Colors.red)),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _handleConfirm,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save Changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeChip(String type, IconData icon, Color color, String label,
      List<CategoryType>? allCategories) {
    final selected = _selectedType == type;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedType = type;
          // Switching type invalidates the previous category (it belonged
          // to the other type) — re-run auto-selection for the new type.
          _categoryTouchedByUser = false;
          _selectedCategory = allCategories != null
              ? matchSuggestedCategory(_categoriesFor(allCategories),
                  widget.transaction.suggestedCategory)
              : null;
        });
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
            width: selected ? 2 : 1,
          ),
          color: selected ? color.withAlpha(20) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: selected ? color : Colors.grey, size: 18),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                color: selected ? color : Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleConfirm() async {
    final amount = double.tryParse(_amountController.text);
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid amount')),
      );
      return;
    }
    final category = _selectedCategory;
    if (category == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a category')),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      await widget.onConfirm(
        amount: amount,
        category: category,
        type: _selectedType,
      );

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e')),
        );
      }
    }
  }
}
