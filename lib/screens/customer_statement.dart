// lib/screens/customer_statement.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';
import '../models.dart';

class CustomerStatementScreen extends StatefulWidget {
  final Customer customer;
  const CustomerStatementScreen({super.key, required this.customer});

  @override State<CustomerStatementScreen> createState() => _CustomerStatementScreenState();
}

class _CustomerStatementScreenState extends State<CustomerStatementScreen> {
  List<dynamic> _ledger = [];
  bool _loading = true;
  int _totalBalance = 0;

  @override void initState() { super.initState(); _fetchStatement(); }

  Future<void> _fetchStatement() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/customers/${widget.customer.id}/statement'));
      if (res.statusCode == 200 && mounted) {
        final data = json.decode(res.body)['data'] as List<dynamic>;
        
        int runningBalance = 0;
        for (var row in data) {
          int debit = (row['debit_amount'] as num).toInt();
          int credit = (row['credit_amount'] as num).toInt();
          // Receivables increase with Debits (Purchases) and decrease with Credits (Payments)
          runningBalance += (debit - credit);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('Statement of Account'),
        actions: [
          IconButton(icon: const Icon(Icons.print, color: Colors.white), onPressed: () {
            showSnack(context, 'Printing coming soon!');
          })
        ],
      ),
      body: Column(
        children: [
          // Customer Info Header
          Container(
            padding: const EdgeInsets.all(20),
            width: double.infinity,
            color: Colors.white,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.customer.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.indigo)),
                Text(widget.customer.phone, style: TextStyle(fontSize: 14, color: Colors.grey[600])),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('TOTAL OUTSTANDING:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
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
                ? const Center(child: Text('No transaction history found for this customer.'))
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
                                  Text(row['entry_no']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.indigo)),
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
                                      const Text('Charged (Dr)', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                      Text(debit > 0 ? '$debit' : '-', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                                    ],
                                  )),
                                  Expanded(child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Paid (Cr)', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                      Text(credit > 0 ? '$credit' : '-', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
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