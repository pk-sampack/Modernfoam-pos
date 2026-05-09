// lib/screens/vendors.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';
import 'vendor_statement.dart';

// ═══════════════════════════════════════════════════════════════
// VENDORS SCREEN
// ═══════════════════════════════════════════════════════════════
class VendorsScreen extends StatefulWidget {
  const VendorsScreen({super.key});

  @override
  State<VendorsScreen> createState() => _VendorsScreenState();
}

class _VendorsScreenState extends State<VendorsScreen> {
  List<dynamic> _vendors = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/vendors'));
      if (res.statusCode == 200) {
        setState(() {
          _vendors = json.decode(res.body)['data'];
        });
      }
    } catch (_) {
      // Ignore errors for now
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _addVendor() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Add Vendor / Supplier',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              decoration: kField('Vendor Name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              decoration: kField('Phone Number'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: balCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: kField('Opening Balance (Amount you owe)'),
            ),
            const SizedBox(height: 16),
            greenBtn('Save Vendor', () async {
              if (nameCtrl.text.isEmpty) return;
              
              await http.post(
                Uri.parse('$kApiUrl/api/vendors'),
                headers: {'Content-Type': 'application/json'},
                body: json.encode({
                  'name': nameCtrl.text,
                  'phone': phoneCtrl.text,
                  'opening_balance': int.tryParse(balCtrl.text) ?? 0
                }),
              );
              
              if (ctx.mounted) {
                Navigator.pop(ctx);
                _fetch();
              }
            })
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vendor Ledger (AP)')),
      floatingActionButton: FloatingActionButton(
        onPressed: _addVendor,
        backgroundColor: kGreen,
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _vendors.length,
              itemBuilder: (_, i) {
                final v = _vendors[i];
                final balance = v['balance'] ?? 0;
                
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Colors.indigo,
                      child: Icon(Icons.storefront, color: Colors.white),
                    ),
                    title: Text(
                      v['name'],
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(v['phone'] ?? ''),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Text(
                              'You Owe:',
                              style: TextStyle(fontSize: 10, color: Colors.grey),
                            ),
                            Text(
                              'PKR $balance',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: balance > 0 ? Colors.red[700] : Colors.green[700],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.receipt_long, color: Colors.blueGrey),
                          tooltip: 'View Statement',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => VendorStatementScreen(vendor: v),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => VendorLedgerScreen(vendor: v),
                        ),
                      ).then((_) => _fetch());
                    },
                  ),
                );
              },
            ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// VENDOR LEDGER SCREEN
// ═══════════════════════════════════════════════════════════════
class VendorLedgerScreen extends StatefulWidget {
  final Map<String, dynamic> vendor;
  const VendorLedgerScreen({super.key, required this.vendor});

  @override
  State<VendorLedgerScreen> createState() => _VendorLedgerScreenState();
}

class _VendorLedgerScreenState extends State<VendorLedgerScreen> {
  List<dynamic> _transactions = [];
  List<dynamic> _paymentAccounts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('$kApiUrl/api/vendors/${widget.vendor['id']}/ledger'),
      );
      final formRes = await http.get(
        Uri.parse('$kApiUrl/api/expenses/form-data'),
      );

      if (res.statusCode == 200 && formRes.statusCode == 200 && mounted) {
        setState(() {
          _transactions = json.decode(res.body)['data'];
          _paymentAccounts = json.decode(formRes.body)['payment_accounts'];
        });
      }
    } catch (_) {
      // Ignore errors
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _addTransaction(String type) {
    final amtCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    int? selectedAccountId;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                type == 'bill'
                    ? 'Record Bill (Money you owe)'
                    : 'Record Payment (Money you paid)',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: kField('Amount (PKR)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: kField(
                  type == 'bill'
                      ? 'Description (e.g. Invoice #123)'
                      : 'Payment Notes',
                ),
              ),

              // ── PAY FROM DROPDOWN (Cash + Bank Accounts with Balances) ──
              if (type == 'payment' && _paymentAccounts.isNotEmpty) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  decoration: kField('Pay From'),
                  items: _paymentAccounts.map<DropdownMenuItem<int>>((acc) {
                    return DropdownMenuItem<int>(
                      value: acc['id'],
                      child: Text(
                        '${acc['account_name']} (Bal: ${acc['balance']})',
                      ),
                    );
                  }).toList(),
                  onChanged: (v) => setS(() => selectedAccountId = v),
                ),
                const SizedBox(height: 5),
                const Text(
                  '⚠ Select the account to deduct money from.',
                  style: TextStyle(fontSize: 11, color: Colors.orange),
                ),
              ],

              const SizedBox(height: 16),
              greenBtn('Save Transaction', () async {
                if (amtCtrl.text.isEmpty) return;

                final dt = DateTime.now();
                final dateString =
                    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

                await http.post(
                  Uri.parse(
                    '$kApiUrl/api/vendors/${widget.vendor['id']}/transactions',
                  ),
                  headers: {'Content-Type': 'application/json'},
                  body: json.encode({
                    'date': dateString,
                    'transaction_type': type,
                    'amount': int.parse(amtCtrl.text),
                    'description': descCtrl.text,
                    'bank_account_id': selectedAccountId,
                  }),
                );

                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  _fetch();
                }
              }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${widget.vendor['name']} Ledger')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _transactions.length,
                    itemBuilder: (_, i) {
                      final t = _transactions[i];
                      final isBill = t['transaction_type'] == 'bill';

                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                isBill ? Colors.red[50] : Colors.green[50],
                            child: Icon(
                              isBill ? Icons.receipt : Icons.payments,
                              color: isBill ? Colors.red : Colors.green,
                            ),
                          ),
                          title: Text(
                            t['description'] ??
                                (isBill ? 'Bill' : 'Payment'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(t['date']),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                isBill
                                    ? '+ PKR ${t['amount']}'
                                    : '- PKR ${t['amount']}',
                                style: TextStyle(
                                  color: isBill ? Colors.red : Colors.green,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Bal: PKR ${t['running_balance']}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 10,
                        offset: const Offset(0, -5),
                      )
                    ],
                  ),
                  child: SafeArea(
                    child: Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            icon: const Icon(Icons.receipt,
                                color: Colors.white),
                            label: const Text(
                              'Record Bill',
                              style: TextStyle(color: Colors.white),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red[700],
                              padding:
                                  const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () => _addTransaction('bill'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            icon: const Icon(Icons.payments,
                                color: Colors.white),
                            label: const Text(
                              'Record Payment',
                              style: TextStyle(color: Colors.white),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green[700],
                              padding:
                                  const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () => _addTransaction('payment'),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              ],
            ),
    );
  }
}