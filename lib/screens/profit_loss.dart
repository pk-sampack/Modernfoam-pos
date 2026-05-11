// lib/screens/profit_loss.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';

class ProfitLossScreen extends StatefulWidget {
  const ProfitLossScreen({super.key});
  @override State<ProfitLossScreen> createState() => _ProfitLossScreenState();
}

class _ProfitLossScreenState extends State<ProfitLossScreen> {
  List<dynamic> _revenueAccounts = [];
  List<dynamic> _expenseAccounts = [];
  bool _loading = true;

  int _totalRevenue = 0;
  int _totalExpenses = 0;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/accounting/profit-loss'));
      if (res.statusCode == 200 && mounted) {
        final data = json.decode(res.body)['data'] as List<dynamic>;
        
        int revTotal = 0;
        int expTotal = 0;
        List<dynamic> revList = [];
        List<dynamic> expList = [];

        for (var acc in data) {
          int debit = (acc['total_debit'] as num).toInt();
          int credit = (acc['total_credit'] as num).toInt();
          
          // Make it bulletproof: Check strings safely OR check the 4000/5000 GL codes
          String type = acc['account_type'].toString().toLowerCase().trim();
          String code = acc['account_code'].toString();
          
          if (type.contains('revenue') || type.contains('income') || code.startsWith('4')) {
            int balance = credit - debit; // Revenue normal balance is Credit
            acc['balance'] = balance;
            revTotal += balance;
            revList.add(acc);
          } else if (type.contains('expense') || type.contains('cogs') || code.startsWith('5')) {
            int balance = debit - credit; // Expense normal balance is Debit
            acc['balance'] = balance;
            expTotal += balance;
            expList.add(acc);
          }
        }

        setState(() {
          _revenueAccounts = revList;
          _expenseAccounts = expList;
          _totalRevenue = revTotal;
          _totalExpenses = expTotal;
        });
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _buildSection(String title, List<dynamic> accounts, int total, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          color: color.withValues(alpha: 0.1),
          width: double.infinity,
          child: Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: color)),
        ),
        ...accounts.map((acc) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${acc['account_code']} - ${acc['account_name']}', style: const TextStyle(fontSize: 15)),
              Text('PKR ${acc['balance']}', style: const TextStyle(fontSize: 15)),
            ],
          ),
        )),
        const Divider(thickness: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total $title', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              Text('PKR $total', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color)),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    int netProfit = _totalRevenue - _totalExpenses;
    bool isProfitable = netProfit >= 0;

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(title: const Text('Profit & Loss (P&L)')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Card(
          elevation: 3,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text('INCOME STATEMENT', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
                ),
                const SizedBox(height: 16),
                
                _buildSection('Revenue', _revenueAccounts, _totalRevenue, Colors.green),
                _buildSection('Expenses', _expenseAccounts, _totalExpenses, Colors.red),

                // NET PROFIT FOOTER
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: isProfitable ? Colors.green[800] : Colors.red[800],
                    borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(12), bottomRight: Radius.circular(12)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('NET PROFIT', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                      Text('PKR $netProfit', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
