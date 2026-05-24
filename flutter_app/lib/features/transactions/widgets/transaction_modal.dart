import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../models/transaction.dart';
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
  bool _loading = false;

  final List<String> _categories = [
    'Food', 'Transport', 'Housing', 'Utilities', 'Entertainment', 'Shopping', 'Health', 'Education', 'Personal', 'Income', 'General'
  ];

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(text: widget.transaction?.amount.toString() ?? '');
    _noteController = TextEditingController(text: widget.transaction?.note ?? '');
    _category = widget.transaction?.category ?? 'General';
    _type = widget.transaction?.type ?? 'expense';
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

    final txn = Transaction(
      id: widget.transaction?.id,
      amount: double.parse(_amountController.text),
      category: _category,
      categoryType: _type == 'income' ? 'salary' : 'need',
      date: widget.transaction?.date ?? DateTime.now().millisecondsSinceEpoch,
      note: _noteController.text,
      type: _type,
      userId: user.uid,
    );

    try {
      if (widget.transaction == null) {
        await ref.read(firestoreServiceProvider).transactions.add(txn.toMap());
      } else {
        await ref.read(firestoreServiceProvider).transactions.doc(txn.id).update(txn.toMap());
      }
      if (mounted) Navigator.pop(context);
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
    return Container(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(widget.transaction == null ? 'Add Transaction' : 'Edit Transaction',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                IconButton(
                  icon: Icon(PhosphorIcons.x(), color: AppColors.textMuted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 20),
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
            const SizedBox(height: 24),
            TextFormField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.textMain),
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixIcon: Icon(PhosphorIcons.currencyDollar(), color: AppColors.primaryColor),
              ),
              validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _category,
              items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
              onChanged: (v) => setState(() => _category = v!),
              decoration: InputDecoration(
                labelText: 'Category',
                prefixIcon: Icon(PhosphorIcons.tag(), color: AppColors.primaryColor),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _noteController,
              decoration: InputDecoration(
                labelText: 'Note (Optional)',
                prefixIcon: Icon(PhosphorIcons.note(), color: AppColors.primaryColor),
              ),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _loading ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: _type == 'expense' ? AppColors.expense : AppColors.income,
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: _loading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : Text(widget.transaction == null ? 'Add Transaction' : 'Save Changes',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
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
