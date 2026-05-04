// lib/screens/shift_report.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../utils.dart';

class ShiftReportScreen extends StatefulWidget {
  const ShiftReportScreen({super.key});
  @override State<ShiftReportScreen> createState() => _ShiftReportScreenState();
}

class _ShiftReportScreenState extends State<ShiftReportScreen> {
  Map<String, dynamic> _data = {};
  bool _loading = true;
  final _actualCashCtrl = TextEditingController();

  @override void initState() { super.initState(); _fetch(); }
  @override void dispose() { _actualCashCtrl.dispose(); super.dispose(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/reports/shift'));
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _data = json.decode(res.body);
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _expected => _data['expected_cash'] ?? 0;
  int get _actual   => int.tryParse(_actualCashCtrl.text) ?? 0;
  int get _variance => _actual - _expected;

  Future<void> _printReport() async {
    final doc = pw.Document();
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80,
      margin: const pw.EdgeInsets.all(12),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Center(child: pw.Text('DAY CLOSE REPORT', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
        pw.Center(child: pw.Text('Date: ${_data['date']}', style: const pw.TextStyle(fontSize: 10))),
        pw.Center(child: pw.Text('Cashier: ${AppSession.name}', style: const pw.TextStyle(fontSize: 10))),
        pw.Divider(),
        
        pw.Text('SYSTEM TOTALS', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
        pw.SizedBox(height: 5),
        _pdfRow('Total Cash Sales', '+ ${_data['cash_sales']}'),
        _pdfRow('Credit Recovery (Vouchers)', '+ ${_data['cash_vouchers']}'),
        _pdfRow('Cash Returns', '- ${_data['cash_returns']}'),
        _pdfRow('Shop Expenses', '- ${_data['expenses']}'),
        pw.Divider(borderStyle: pw.BorderStyle.dashed),
        
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('EXPECTED CASH IN TILL', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.Text('PKR $_expected', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ]),
        pw.Divider(),
        
        pw.SizedBox(height: 10),
        pw.Text('CASHIER AUDIT', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
        pw.SizedBox(height: 5),
        _pdfRow('Actual Cash Counted', 'PKR $_actual'),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Variance (Short/Over)', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.Text('PKR $_variance', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ]),
        
        pw.SizedBox(height: 15),
        pw.Text('OTHER METRICS', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
        pw.SizedBox(height: 5),
        _pdfRow('Total Bank/Card Sales', 'PKR ${_data['bank_sales']}'),
        _pdfRow('Total Credit Sales', 'PKR ${_data['credit_sales']}'),
        
        pw.SizedBox(height: 30),
        pw.Center(child: pw.Text('_________________________')),
        pw.Center(child: pw.Text('Manager Signature', style: const pw.TextStyle(fontSize: 10))),
      ]),
    ));
    await Printing.layoutPdf(onLayout: (_) async => doc.save(), name: 'ShiftReport_${_data['date']}');
  }

  pw.Widget _pdfRow(String l, String v) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(l, style: const pw.TextStyle(fontSize: 10)),
      pw.Text(v, style: const pw.TextStyle(fontSize: 10)),
    ])
  );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('Day Close / Audit'),
        actions: [
          IconButton(icon: const Icon(Icons.print, color: Colors.white), onPressed: _printReport),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Date: ${_data['date']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 16),
          
          // Drawer Breakdown Card
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Cash Drawer Breakdown', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
                const Divider(),
                _buildRow('Cash Sales', '+ PKR ${_data['cash_sales']}', Colors.green),
                _buildRow('Credit Recovery (Vouchers)', '+ PKR ${_data['cash_vouchers']}', Colors.green),
                _buildRow('Cash Returns', '- PKR ${_data['cash_returns']}', Colors.red),
                _buildRow('Shop Expenses', '- PKR ${_data['expenses']}', Colors.red),
                const Divider(thickness: 2),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Text('EXPECTED CASH', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  Text('PKR $_expected', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22, color: Colors.indigo)),
                ]),
              ]),
            ),
          ),
          
          const SizedBox(height: 20),
          
          // Audit Card
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Reconciliation', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 12),
                TextField(
                  controller: _actualCashCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (v) => setState(() {}),
                  decoration: kField('Enter Actual Cash Counted', icon: Icons.payments).copyWith(
                    filled: true, fillColor: Colors.blueGrey[50],
                  ),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _variance == 0 ? Colors.green[50] : (_variance > 0 ? Colors.blue[50] : Colors.red[50]),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _variance == 0 ? Colors.green : (_variance > 0 ? Colors.blue : Colors.red)),
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(
                      _variance == 0 ? 'Perfect Match' : (_variance > 0 ? 'Cash OVER' : 'Cash SHORT'),
                      style: TextStyle(fontWeight: FontWeight.bold, color: _variance == 0 ? Colors.green[800] : (_variance > 0 ? Colors.blue[800] : Colors.red[800])),
                    ),
                    Text(
                      'PKR ${_variance.abs()}',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: _variance == 0 ? Colors.green[800] : (_variance > 0 ? Colors.blue[800] : Colors.red[800])),
                    ),
                  ]),
                ),
              ]),
            ),
          ),

          const SizedBox(height: 20),
          greenBtn('Print End of Day Report', _printReport, icon: Icons.print),
        ]),
      ),
    );
  }

  Widget _buildRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: const TextStyle(fontSize: 15)),
        Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
      ]),
    );
  }
}