// lib/screens/vendor_statement.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../utils.dart';

class VendorStatementScreen extends StatefulWidget {
  final Map<String, dynamic> vendor; 
  const VendorStatementScreen({super.key, required this.vendor});

  @override State<VendorStatementScreen> createState() => _VendorStatementScreenState();
}

class _VendorStatementScreenState extends State<VendorStatementScreen> {
  List<dynamic> _ledger = [];
  bool _loading = true;
  int _totalBalance = 0;

  @override void initState() { super.initState(); _fetchStatement(); }

  Future<void> _fetchStatement() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/vendors/${widget.vendor['id']}/statement'));
      if (res.statusCode == 200 && mounted) {
        final data = json.decode(res.body)['data'] as List<dynamic>;
        
        int runningBalance = 0;
        for (var row in data) {
          int debit = (row['debit_amount'] as num).toInt();
          int credit = (row['credit_amount'] as num).toInt();
          // Payables increase with Credits (Bills) and decrease with Debits (Payments)
          runningBalance += (credit - debit);
          row['balance'] = runningBalance;
        }

        setState(() {
          _ledger = data;
          _totalBalance = runningBalance;
        });
      }
    } catch (e) {
      debugPrint('Error fetching statement: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // PDF GENERATION LOGIC
  // ═══════════════════════════════════════════════════════════════
  Future<void> _generateAndPrintPDF() async {
    final doc = pw.Document();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return [
            // Header
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Modern Foam Center', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey700)),
                    pw.Text('Point of Sale & ERP System', style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
                  ]
                ),
                pw.Text('VENDOR STATEMENT', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
              ]
            ),
            pw.SizedBox(height: 10),
            pw.Divider(thickness: 2, color: PdfColors.blueGrey100),
            pw.SizedBox(height: 20),

            // Vendor Info & Balances
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Account Of:', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.grey600)),
                    pw.Text(widget.vendor['name'] ?? 'Unknown Vendor', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                    if (widget.vendor['phone'] != null && widget.vendor['phone'].toString().isNotEmpty) 
                      pw.Text(widget.vendor['phone']),
                  ]
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Date Generated:', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.grey600)),
                    pw.Text(DateTime.now().toString().substring(0, 10)),
                    pw.SizedBox(height: 10),
                    pw.Text('Total Payable:', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.grey600)),
                    pw.Text('PKR $_totalBalance', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _totalBalance > 0 ? PdfColors.red700 : PdfColors.green700)),
                  ]
                ),
              ]
            ),
            pw.SizedBox(height: 30),

            // Data Table
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 10),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey500),
              cellStyle: const pw.TextStyle(fontSize: 10),
              cellPadding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              cellAlignment: pw.Alignment.centerRight,
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerLeft,
              },
              headers: ['Date', 'Ref', 'Description', 'Bill (Cr)', 'Paid (Dr)', 'Balance'],
              data: _ledger.map((row) {
                final debit = (row['debit_amount'] as num).toInt();
                final credit = (row['credit_amount'] as num).toInt();
                return [
                  row['date']?.toString().substring(0, 10) ?? '',
                  row['entry_no']?.toString() ?? '',
                  row['description']?.toString() ?? '',
                  credit > 0 ? credit.toString() : '-',
                  debit > 0 ? debit.toString() : '-',
                  row['balance'].toString(),
                ];
              }).toList(),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => doc.save(),
      name: 'Vendor_Statement_${(widget.vendor['name'] ?? 'Vendor').replaceAll(' ', '_')}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('Vendor Statement'),
        backgroundColor: Colors.blueGrey,
        actions: [
          IconButton(
            icon: const Icon(Icons.print, color: Colors.white), 
            tooltip: 'Print / Save PDF',
            onPressed: _ledger.isEmpty ? null : _generateAndPrintPDF, // 🟢 Triggers the PDF!
          )
        ],
      ),
      body: Column(
        children: [
          // Vendor Info Header
          Container(
            padding: const EdgeInsets.all(20),
            width: double.infinity,
            color: Colors.white,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.vendor['name'] ?? 'Unknown Vendor', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                if (widget.vendor['phone'] != null) Text(widget.vendor['phone'], style: TextStyle(fontSize: 14, color: Colors.grey[600])),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('TOTAL PAYABLE:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    Text('PKR $_totalBalance', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: _totalBalance > 0 ? Colors.red[700] : Colors.green[700])),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Ledger Table
          Expanded(
            child: _loading 
              ? const Center(child: CircularProgressIndicator())
              : _ledger.isEmpty
                ? const Center(child: Text('No transaction history found for this vendor.'))
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _ledger.length,
                    itemBuilder: (context, index) {
                      final row = _ledger[index];
                      final debit = (row['debit_amount'] as num).toInt();
                      final credit = (row['credit_amount'] as num).toInt();
                      
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(row['date']?.toString().substring(0, 10) ?? '', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                                  Text(row['entry_no']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.blueGrey)),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(row['description']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                              const Divider(),
                              Row(
                                children: [
                                  Expanded(child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Bill (Cr)', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                      Text(credit > 0 ? '$credit' : '-', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                                    ],
                                  )),
                                  Expanded(child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Paid (Dr)', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                      Text(debit > 0 ? '$debit' : '-', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                                    ],
                                  )),
                                  Expanded(child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      const Text('Balance', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                      Text('${row['balance']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                    ],
                                  )),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}