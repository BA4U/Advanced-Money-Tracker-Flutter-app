import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';
import '../utils/formatters.dart';
import '../../features/transactions/models/transaction.dart';
import '../../features/transactions/models/category_type.dart';
import '../../features/goals/models/goal.dart';
import '../../features/loans/models/loan.dart';
import 'dart:convert';
import 'dart:io' as io;
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:excel/excel.dart';

// Conditional import for web
import 'pdf_service_stub.dart' if (dart.library.html) 'dart:html' as html;

final exportServiceProvider = Provider((ref) => ExportService());

class ExportService {
  final PdfColor primaryColor = PdfColor.fromInt(0xFF00A3FF);
  final PdfColor incomeColor = PdfColor.fromInt(0xFF10B981);
  final PdfColor expenseColor = PdfColor.fromInt(0xFFEF4444);
  final PdfColor bgDark = PdfColor.fromInt(0xFF0B0F19);
  final PdfColor textMuted = PdfColor.fromInt(0xFF9CA3AF);

  Future<void> exportToCsv(List<Transaction> transactions) async {
    List<List<dynamic>> rows = [];
    
    // Header
    rows.add(["Date", "Category", "Type", "Amount", "Note"]);

    for (var t in transactions) {
      final date = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.fromMillisecondsSinceEpoch(t.date));
      rows.add([
        date,
        t.category,
        t.type.toUpperCase(),
        t.amount,
        t.note,
      ]);
    }

    String csvData = const ListToCsvConverter().convert(rows);
    final fileName = "AMT_Export_${DateTime.now().millisecondsSinceEpoch}.csv";

    if (kIsWeb) {
      final bytes = utf8.encode(csvData);
      _downloadWeb(bytes, fileName, 'text/csv');
    } else {
      final directory = await getTemporaryDirectory();
      final path = "${directory.path}/$fileName";
      final file = io.File(path);
      await file.writeAsString(csvData);
      await Share.shareXFiles([XFile(path)], text: 'Financial Export from AMT');
    }
  }

  Future<void> exportToExcel(List<Transaction> transactions) async {
    var excel = Excel.createExcel();
    Sheet sheetObject = excel['Financial Report'];
    excel.delete('Sheet1');

    // Headers
    sheetObject.appendRow([
      TextCellValue('Date'),
      TextCellValue('Category'),
      TextCellValue('Type'),
      TextCellValue('Amount'),
      TextCellValue('Note')
    ]);

    for (var t in transactions) {
      final date = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.fromMillisecondsSinceEpoch(t.date));
      sheetObject.appendRow([
        TextCellValue(date),
        TextCellValue(t.category),
        TextCellValue(t.type.toUpperCase()),
        DoubleCellValue(t.amount),
        TextCellValue(t.note)
      ]);
    }

    final fileName = "AMT_Export_${DateTime.now().millisecondsSinceEpoch}.xlsx";
    final bytes = excel.encode();
    if (bytes == null) return;

    if (kIsWeb) {
      _downloadWeb(bytes, fileName, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    } else {
      final directory = await getTemporaryDirectory();
      final path = "${directory.path}/$fileName";
      final file = io.File(path);
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(path)], text: 'Financial Export from AMT');
    }
  }

  void _downloadWeb(List<int> bytes, String fileName, String mimeType) {
    final dynamic blob = html.Blob([bytes]);
    final dynamic url = html.Url.createObjectUrlFromBlob(blob);
    final dynamic anchor = html.document.createElement('a');
    anchor.href = url;
    anchor.style.display = 'none';
    anchor.download = fileName;
    html.document.body!.children.add(anchor);
    anchor.click();
    html.document.body!.children.remove(anchor);
    html.Url.revokeObjectUrl(url);
  }

  Future<pw.MemoryImage> _loadLogo() async {
    final data = await rootBundle.load('assets/images/logo_square.png');
    return pw.MemoryImage(data.buffer.asUint8List());
  }

  Future<void> generateTransactionReceipt(Transaction transaction) async {
    final pdf = pw.Document();
    final logo = await _loadLogo();
    final dateStr = DateFormat('MMM dd, yyyy - hh:mm a').format(
      DateTime.fromMillisecondsSinceEpoch(transaction.date),
    );

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return pw.Stack(
            children: [
              pw.Positioned.fill(
                child: pw.Center(
                  child: pw.Opacity(
                    opacity: 0.06,
                    child: pw.Image(logo, width: 260),
                  ),
                ),
              ),
              pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _buildHeader('Transaction Receipt', logo: logo),
              pw.SizedBox(height: 40),
              pw.Container(
                padding: const pw.EdgeInsets.all(24),
                decoration: const pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.all(pw.Radius.circular(12)),
                ),
                child: pw.Column(
                  children: [
                    _buildReceiptRow('Status', 'COMPLETED', color: incomeColor),
                    pw.Divider(color: PdfColors.grey300),
                    _buildReceiptRow('Transaction ID', transaction.id ?? 'N/A'),
                    _buildReceiptRow('Date', dateStr),
                    _buildReceiptRow('Category', transaction.category),
                    _buildReceiptRow('Type', transaction.type.toUpperCase(), 
                      color: transaction.type == 'income' ? incomeColor : expenseColor),
                    pw.SizedBox(height: 20),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('AMOUNT', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textMuted)),
                        pw.Text(
                          '${transaction.type == 'income' ? '+' : '-'}${Formatters.number(transaction.amount)}',
                          style: pw.TextStyle(
                            fontSize: 28, 
                            fontWeight: pw.FontWeight.bold, 
                            color: transaction.type == 'income' ? incomeColor : expenseColor
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (transaction.note.isNotEmpty) ...[
                pw.SizedBox(height: 24),
                pw.Text('NOTE', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: textMuted)),
                pw.SizedBox(height: 8),
                pw.Text(transaction.note, style: const pw.TextStyle(fontSize: 14)),
              ],
              pw.Spacer(),
              _buildFooter(),
            ],
          ),
            ],
          );
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'receipt_${transaction.id ?? 'new'}.pdf',
    );
  }

  Future<void> generateTransactionsReport(
    List<Transaction> transactions, 
    String title, 
    {
      Map<String, String>? profileInfo, 
      List<CategoryType>? categoryTypes,
      List<Goal>? goals,
      List<Loan>? loans,
    }
  ) async {
    final pdf = pw.Document();
    final logo = await _loadLogo();

    double totalIncome = 0;
    double totalExpense = 0;
    final Map<String, double> catMap = {};

    for (var t in transactions) {
      if (t.type == 'income') {
        totalIncome += t.amount;
      } else {
        totalExpense += t.amount;
        catMap.update(t.category, (v) => v + t.amount, ifAbsent: () => t.amount);
      }
    }

    final sortedCats = catMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          buildBackground: (pw.Context context) => pw.Center(
            child: pw.Opacity(
              opacity: 0.06,
              child: pw.Image(logo, width: 260),
            ),
          ),
        ),
        header: (pw.Context context) => _buildHeader(title, logo: logo),
        footer: (pw.Context context) => _buildFooter(context),
        build: (pw.Context context) => [
          pw.SizedBox(height: 20),
          if (profileInfo != null) _buildProfileSection(profileInfo),
          pw.SizedBox(height: 20),
          _buildSummarySection(totalIncome, totalExpense),
          pw.SizedBox(height: 30),
          
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                flex: 1,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('CATEGORY BREAKDOWN', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textMuted)),
                    pw.SizedBox(height: 12),
                    ...sortedCats.take(8).map((e) => pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 8),
                      child: pw.Row(
                        children: [
                          pw.Text(e.key, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                          pw.Spacer(),
                          pw.Text(Formatters.number(e.value), style: pw.TextStyle(fontSize: 9, color: expenseColor)),
                        ],
                      ),
                    )),
                  ],
                ),
              ),
              pw.SizedBox(width: 40),
              pw.Expanded(
                flex: 1,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('FINANCIAL HEALTH', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textMuted)),
                    pw.SizedBox(height: 12),
                    pw.Text('Your top spending category is "${sortedCats.isNotEmpty ? sortedCats.first.key : 'N/A'}", which accounts for ${totalExpense > 0 ? ((sortedCats.first.value / totalExpense) * 100).toStringAsFixed(1) : 0}% of your expenses.',
                      style: const pw.TextStyle(fontSize: 9, lineSpacing: 1.5)),
                  ],
                ),
              ),
            ],
          ),

          if (goals != null && goals.isNotEmpty) ...[
            pw.SizedBox(height: 30),
            pw.Text('SAVINGS GOALS', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textMuted)),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: ['GOAL', 'TARGET', 'SAVED', 'PROGRESS', 'DUE DATE'],
              data: goals.map((g) {
                final date = DateFormat('MMM dd, yyyy').format(DateTime.fromMillisecondsSinceEpoch(g.targetDate));
                return [
                  g.name,
                  Formatters.number(g.targetAmount),
                  Formatters.number(g.currentSaved),
                  '${(g.progress * 100).toStringAsFixed(0)}%',
                  date,
                ];
              }).toList(),
              headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8),
              headerDecoration: pw.BoxDecoration(color: primaryColor),
              cellHeight: 22,
              cellStyle: const pw.TextStyle(fontSize: 7),
              rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey100, width: 0.5))),
              headerAlignment: pw.Alignment.centerLeft,
            ),
          ],

          if (loans != null && loans.isNotEmpty) ...[
            pw.SizedBox(height: 30),
            pw.Text('LOANS & EMIs', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textMuted)),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: ['LOAN NAME', 'TOTAL', 'REMAINING', 'EMI', 'INTEREST', 'END DATE'],
              data: loans.map((l) {
                final date = DateFormat('MMM dd, yyyy').format(DateTime.fromMillisecondsSinceEpoch(l.endDate));
                return [
                  l.name,
                  Formatters.number(l.totalAmount),
                  Formatters.number(l.remainingAmount),
                  Formatters.number(l.emiAmount),
                  '${l.interestRate.toStringAsFixed(1)}%',
                  date,
                ];
              }).toList(),
              headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8),
              headerDecoration: pw.BoxDecoration(color: expenseColor),
              cellHeight: 22,
              cellStyle: const pw.TextStyle(fontSize: 7),
              rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey100, width: 0.5))),
              headerAlignment: pw.Alignment.centerLeft,
            ),
          ],

          pw.SizedBox(height: 30),
          pw.Text('TRANSACTION DETAILS', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textMuted)),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['DATE', 'CATEGORY', 'TYPE', 'AMOUNT', 'NOTE'],
            data: transactions.map((t) {
              final date = DateFormat('MMM dd, yy').format(DateTime.fromMillisecondsSinceEpoch(t.date));
              return [
                date, 
                t.category, 
                t.type.toUpperCase(), 
                '${t.type == 'income' ? '+' : '-'}${Formatters.number(t.amount)}', 
                t.note
              ];
            }).toList(),
            headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 9),
            headerDecoration: pw.BoxDecoration(color: bgDark),
            cellHeight: 25,
            cellStyle: const pw.TextStyle(fontSize: 8),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey100, width: 0.5))),
            headerAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.center,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerLeft,
            },
          ),
        ],
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'AMT_Report_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
    );
  }

  pw.Widget _buildHeader(String title, {pw.ImageProvider? logo}) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 16),
          decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey200, width: 2))),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Row(
                children: [
                  if (logo != null) ...[
                    pw.Image(logo, width: 44, height: 44),
                    pw.SizedBox(width: 14),
                  ],
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('ADVANCED MONEY TRACKER', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: primaryColor)),
                      pw.SizedBox(height: 4),
                      pw.Text(title, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: bgDark)),
                    ],
                  ),
                ],
              ),
              pw.Text(DateFormat('MMM dd, yyyy').format(DateTime.now()), style: pw.TextStyle(color: textMuted, fontSize: 12)),
            ],
          ),
        ),
        pw.Container(height: 3, color: primaryColor, margin: const pw.EdgeInsets.only(top: 8, bottom: 4)),
      ],
    );
  }

  pw.Widget _buildProfileSection(Map<String, String> info) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(16),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey50,
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
      ),
      child: pw.Row(
        children: [
          pw.Expanded(child: _buildInfoItem('User Name', info['name'] ?? 'N/A')),
          pw.Expanded(child: _buildInfoItem('Email', info['email'] ?? 'N/A')),
          pw.SizedBox(width: 10),
        ],
      ),
    );
  }

  pw.Widget _buildSummarySection(double income, double expense) {
    final balance = income - expense;
    return pw.Row(
      children: [
        pw.Expanded(child: _buildSummaryBox('TOTAL INCOME', income, incomeColor)),
        pw.SizedBox(width: 12),
        pw.Expanded(child: _buildSummaryBox('TOTAL EXPENSE', expense, expenseColor)),
        pw.SizedBox(width: 12),
        pw.Expanded(child: _buildSummaryBox('NET SAVINGS', balance, balance >= 0 ? primaryColor : expenseColor)),
      ],
    );
  }

  pw.Widget _buildSummaryBox(String label, double value, PdfColor color) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(16),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey200),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: textMuted)),
          pw.SizedBox(height: 6),
          pw.Text(Formatters.number(value), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  pw.Widget _buildInfoItem(String label, String value) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(label, style: pw.TextStyle(fontSize: 9, color: textMuted, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(value, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
      ],
    );
  }

  pw.Widget _buildReceiptRow(String label, String value, {PdfColor? color}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(color: textMuted, fontSize: 12)),
          pw.Text(value, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: color, fontSize: 12)),
        ],
      ),
    );
  }

  pw.Widget _buildFooter([pw.Context? context]) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 20),
      padding: const pw.EdgeInsets.symmetric(vertical: 10),
      decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: PdfColors.grey200))),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Generated by Advanced Money Tracker AI', style: pw.TextStyle(color: textMuted, fontSize: 10)),
          if (context != null)
            pw.Text('Page ${context.pageNumber} / ${context.pagesCount}', style: pw.TextStyle(color: textMuted, fontSize: 10)),
        ],
      ),
    );
  }
}
