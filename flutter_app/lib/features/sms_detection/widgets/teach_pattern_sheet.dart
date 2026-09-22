import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/widgets/option_picker_sheet.dart';
import '../../transactions/models/category_type.dart';
import '../../transactions/models/transaction.dart' as app;
import '../../transactions/providers/category_provider.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/detected_sms_transaction.dart';
import '../models/user_sms_pattern.dart';
import '../providers/sms_detection_providers.dart';
import '../utils/bank_name_helper.dart';
import '../utils/category_matcher.dart';
import '../utils/pattern_anchor.dart';

/// Guided "teach the app this SMS format" flow — the user confirms the
/// amount and picks a type/category, no regex authoring involved. Also adds
/// this specific message as a real transaction right away, so the message
/// that prompted the teaching isn't left unhandled.
class TeachPatternSheet extends ConsumerStatefulWidget {
  final DetectedSmsTransaction source;

  const TeachPatternSheet({super.key, required this.source});

  @override
  ConsumerState<TeachPatternSheet> createState() => _TeachPatternSheetState();
}

class _TeachPatternSheetState extends ConsumerState<TeachPatternSheet> {
  late TextEditingController _amountController;
  late RegExpMatch? _originalMatch;
  String _selectedType = 'expense';
  CategoryType? _selectedCategory;
  bool _categoryTouchedByUser = false;
  bool _saving = false;

  String get _body => widget.source.smsSnippet;

  @override
  void initState() {
    super.initState();
    _originalMatch = detectAmountMatch(_body);
    final detected = _originalMatch?.group(1)?.replaceAll(',', '') ??
        (widget.source.parsedAmount != null
            ? Formatters.amountInput(widget.source.parsedAmount!)
            : null) ??
        '';
    _amountController = TextEditingController(text: detected);
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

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
              Text('Teach app this format',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                'From ${prettyBankName(widget.source.sender)} — confirm the amount below and we\'ll recognize messages like this automatically next time.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withAlpha(120),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_body, style: theme.textTheme.bodySmall),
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
                  helperText: 'Confirm this is the transaction amount in the message',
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
                        options, widget.source.suggestedCategory);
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
                  onPressed: _saving ? null : _handleTeach,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Add & Teach'),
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
          _categoryTouchedByUser = false;
          _selectedCategory = allCategories != null
              ? matchSuggestedCategory(
                  _categoriesFor(allCategories), widget.source.suggestedCategory)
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

  Future<void> _handleTeach() async {
    final amountText = _amountController.text.trim();
    final amount = double.tryParse(amountText);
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
      final anchor = buildPatternAnchor(
        body: _body,
        confirmedAmount: amountText,
        originalMatch: _originalMatch,
      );

      final pattern = UserSmsPattern(
        id: 'user_${DateTime.now().millisecondsSinceEpoch}',
        sender: widget.source.sender,
        textBefore: anchor.textBefore,
        textAfter: anchor.textAfter,
        transactionType: _selectedType,
        categoryHint: category.name,
      );

      final user = ref.read(currentUserProvider);
      String? realTxnId;
      if (user != null) {
        final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
        realTxnId = await ref.read(firestoreServiceProvider).addTransaction(
              app.Transaction(
                amount: amount,
                category: category.name,
                categoryId: category.id,
                categoryType: category.transactionType,
                date: widget.source.receivedAt,
                note: prettyBankName(widget.source.sender),
                type: _selectedType,
                userId: user.uid,
                workspaceId: workspaceId,
                icon: category.icon,
                detectedFromSms: true,
              ),
            );
      }

      await ref.read(teachSmsPatternProvider)(
        pattern,
        widget.source,
        confirmedAmount: amount,
        realTxnId: realTxnId,
      );

      if (mounted) Navigator.of(context).pop(true);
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
