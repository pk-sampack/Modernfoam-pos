// lib/screens/expenses.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<dynamic> _recentExpenses = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetchExpenses();
  }

  Future<void> _fetchExpenses() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/expenses/recent'));
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _recentExpenses = json.decode(res.body)['data'];
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showAddExpenseModal() async {
    // Fetch dropdown data first
    showDialog(context: context, builder: (_) => const Center(child: CircularProgressIndicator()));
    
    List<dynamic> expenseAccounts = [];
    List<dynamic> paymentAccounts = [];
    
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/expenses/form-data'));
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        expenseAccounts = data['expense_accounts'];
        paymentAccounts = data['payment_accounts'];
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context); // Close loading
      showSnack(context, 'Failed to load accounts', color: Colors.red);
      return;
    }
    
    if (!mounted) return;
    Navigator.pop(context); // Close loading dialog

    if (expenseAccounts.isEmpty || paymentAccounts.isEmpty) {
      showSnack(context, 'Please ensure you have Expense and Cash/Bank accounts set up in your Chart of Accounts.', color: Colors.orange);
      return;
    }

    final amtCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    int? selectedExpenseId = expenseAccounts.first['id'];
    int? selectedPaymentId = paymentAccounts.first['id'];
    
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(
            left: 20, right: 20, top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.money_off, color: Colors.red),
                  SizedBox(width: 10),
                  Text('Log Daily Expense', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 20),
              
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: kField('Amount (PKR)', icon: Icons.payments),
              ),
              const SizedBox(height: 12),
              
              TextField(
                controller: descCtrl,
                decoration: kField('Description (e.g., Tea for shop)', icon: Icons.description),
              ),
              const SizedBox(height: 16),

              const Text('Expense Category:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 4),
              DropdownButtonFormField<int>(
                initialValue: selectedExpenseId,
                decoration: kField(''),
                items: expenseAccounts.map((a) => DropdownMenuItem<int>(
                  value: a['id'],
                  child: Text('${a['account_name']} (${a['account_code']})'),
                )).toList(),
                onChanged: (v) => setS(() => selectedExpenseId = v),
              ),
              const SizedBox(height: 16),

              const Text('Paid From:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 4),
              DropdownButtonFormField<int>(
                initialValue: selectedPaymentId,
                decoration: kField(''),
                items: paymentAccounts.map((a) => DropdownMenuItem<int>(
                  value: a['id'],
                  child: Text('${a['account_name']} (${a['account_code']})'),
                )).toList(),
                onChanged: (v) => setS(() => selectedPaymentId = v),
              ),
              
              const SizedBox(height: 24),
              greenBtn('Save Expense', () async {
                final amt = int.tryParse(amtCtrl.text) ?? 0;
                if (amt <= 0) {
                  showSnack(ctx, 'Enter a valid amount', color: Colors.red);
                  return;
                }
                
                final dt = DateTime.now();
                final dateString = '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

                final res = await http.post(
                  Uri.parse('$kApiUrl/api/expenses'),
                  headers: {'Content-Type': 'application/json'},
                  body: json.encode({
                    'amount': amt,
                    'description': descCtrl.text.isEmpty ? 'Misc Expense' : descCtrl.text,
                    'date': dateString,
                    'expense_account_id': selectedExpenseId,
                    'payment_account_id': selectedPaymentId,
                  })
                );

                if (!ctx.mounted) return;
                if (res.statusCode == 200) {
                  Navigator.pop(ctx);
                  if (!mounted) return;
                  showSnack(context, 'Expense logged successfully!');
                  _fetchExpenses();
                }
              }, icon: Icons.save),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(title: const Text('Daily Expenses')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Colors.red[600],
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Log Expense', style: TextStyle(color: Colors.white)),
        onPressed: _showAddExpenseModal,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _recentExpenses.isEmpty
              ? const Center(child: Text('No recent expenses found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _recentExpenses.length,
                  itemBuilder: (_, i) {
                    final exp = _recentExpenses[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Colors.red[50],
                          child: const Icon(Icons.receipt_long, color: Colors.red),
                        ),
                        title: Text(exp['description'] ?? 'Expense', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${exp['category']}  •  ${exp['date']}'),
                        trailing: Text(
                          '- PKR ${exp['amount']}',
                          style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
