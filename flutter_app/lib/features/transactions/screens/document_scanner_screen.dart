import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/vision_service.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/widgets/loading_widget.dart';
import '../models/transaction.dart';
import '../models/category_type.dart';
import 'package:intl/intl.dart';

class DocumentScannerScreen extends ConsumerStatefulWidget {
  const DocumentScannerScreen({super.key});

  @override
  ConsumerState<DocumentScannerScreen> createState() => _DocumentScannerScreenState();
}

class _DocumentScannerScreenState extends ConsumerState<DocumentScannerScreen> {
  File? _image;
  bool _isProcessing = false;
  List<Map<String, dynamic>> _detectedTransactions = [];
  final ImagePicker _picker = ImagePicker();

  Future<void> _pickImage(ImageSource source) async {
    final pickedFile = await _picker.pickImage(source: source);
    if (pickedFile != null) {
      setState(() {
        _image = File(pickedFile.path);
        _detectedTransactions = [];
      });
      _processImage();
    }
  }

  Future<void> _processImage() async {
    if (_image == null) return;

    setState(() => _isProcessing = true);

    try {
      final visionService = ref.read(visionServiceProvider);
      final geminiService = ref.read(geminiServiceProvider);
      final userId = ref.read(currentUserProvider)?.uid;

      if (userId == null) throw Exception("User not logged in");

      // 1. OCR
      final text = await visionService.recognizeText(_image!);
      
      // 2. AI Parsing
      final transactions = await geminiService.parseDocument(userId, text);
      
      setState(() {
        _detectedTransactions = transactions;
        _isProcessing = false;
      });
    } catch (e) {
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Error processing document: $e"), backgroundColor: AppColors.expense),
      );
    }
  }

  Future<void> _saveTransactions() async {
    final firestore = ref.read(firestoreServiceProvider);
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() => _isProcessing = true);

    try {
      for (var txData in _detectedTransactions) {
        final amount = (txData['amount'] as num).toDouble();
        final type = txData['type'] == 'income' ? 'income' : 'expense';
        
        final tx = Transaction(
          userId: user.uid,
          amount: amount,
          category: txData['category'] ?? 'General',
          categoryType: type == 'income' ? 'salary' : 'need',
          type: type,
          note: txData['note'] ?? 'Scanned Transaction',
          date: txData['date'] != null 
              ? DateTime.parse(txData['date']).millisecondsSinceEpoch 
              : DateTime.now().millisecondsSinceEpoch,
        );

        await firestore.transactions.add(tx.toMap());
        
        // Trigger Free Marketing Rules Logic
        firestore.processMarketingRules(
          user.uid, 
          tx.toMap(), 
          (title, body) => ref.read(localNotificationServiceProvider).showNotification(
            id: DateTime.now().millisecondsSinceEpoch.hashCode + tx.hashCode,
            title: title,
            body: body,
          )
        );
      }

      setState(() => _isProcessing = false);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Successfully added ${_detectedTransactions.length} transactions"),
            backgroundColor: AppColors.income,
          ),
        );
      }
    } catch (e) {
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Error saving: $e"), backgroundColor: AppColors.expense),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        title: const Text('Scan Document', style: TextStyle(fontWeight: FontWeight.w900)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: _image == null 
              ? _buildEmptyState()
              : _isProcessing 
                ? const LoadingWidget(message: "Analyzing document...")
                : _buildResultsList(),
          ),
          if (_image != null && !_isProcessing) _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: AppColors.surface,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primaryColor.withOpacity(0.2), width: 2),
            ),
            child: Icon(PhosphorIcons.scan(PhosphorIconsStyle.bold), size: 64, color: AppColors.primaryColor),
          ),
          const SizedBox(height: 24),
          const Text(
            'Scan Receipts or Statements',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textMain),
          ),
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              'Take a photo of a receipt or bank statement. Our AI will automatically extract and categorize transactions.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          const SizedBox(height: 40),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildPickerBtn(ImageSource.camera, 'Camera', PhosphorIcons.camera()),
              const SizedBox(width: 20),
              _buildPickerBtn(ImageSource.gallery, 'Gallery', PhosphorIcons.image()),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPickerBtn(ImageSource source, String label, IconData icon) {
    return ElevatedButton.icon(
      onPressed: () => _pickImage(source),
      icon: Icon(icon),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textMain,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: AppColors.border.withOpacity(0.5)),
      ),
    );
  }

  Widget _buildResultsList() {
    if (_detectedTransactions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(PhosphorIcons.warningCircle(), size: 48, color: AppColors.warning),
            const SizedBox(height: 16),
            const Text("No transactions detected", style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold)),
            TextButton(onPressed: () => setState(() => _image = null), child: const Text("Try another photo")),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(24),
      itemCount: _detectedTransactions.length,
      itemBuilder: (context, index) {
        final tx = _detectedTransactions[index];
        final isIncome = tx['type'] == 'income';
        final color = isIncome ? AppColors.income : AppColors.expense;

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border.withOpacity(0.1)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: color.withOpacity(0.1), shape: BoxShape.circle),
                child: Icon(isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown(), color: color, size: 20),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tx['note'] ?? 'Unknown', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
                    Text('${tx['category']} • ${tx['date'] ?? 'No Date'}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                  ],
                ),
              ),
              Text(
                '${isIncome ? '+' : '-'}${NumberFormat.currency(symbol: '₹', decimalDigits: 0).format(tx['amount'])}',
                style: TextStyle(fontWeight: FontWeight.w900, color: color, fontSize: 16),
              ),
              IconButton(
                onPressed: () => setState(() => _detectedTransactions.removeAt(index)),
                icon: Icon(PhosphorIcons.trash(), size: 18, color: AppColors.expense.withOpacity(0.5)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 10)],
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() => _image = null),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                side: const BorderSide(color: AppColors.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: const Text('Cancel', style: TextStyle(color: AppColors.textMain)),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: _detectedTransactions.isEmpty ? null : _saveTransactions,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: Text('Add ${_detectedTransactions.length} Transactions', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}
