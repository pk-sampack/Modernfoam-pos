// lib/screens/trial_balance.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';

class TrialBalanceScreen extends StatefulWidget {
  const TrialBalanceScreen({super.key});
  @override State<TrialBalanceScreen> createState() => _TrialBalanceScreenState();
}

class _TrialBalanceScreenState extends State<TrialBalanceScreen> {
  List<dynamic> _accounts = [];
  bool _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/accounting/trial-balance'));
      if (res.statusCode == 200 && mounted) {
        setState(() => _accounts = json.decode(res.body)['data']);
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    // Calculate Grand Totals
    int grandTotalDebit = 0;
    int grandTotalCredit = 0;
    for (var acc in _accounts) {
      grandTotalDebit += (acc['total_debit'] as num).toInt();
      grandTotalCredit += (acc['total_credit'] as num).toInt();
    }
    
    // Check if the books are balanced
    bool isBalanced = grandTotalDebit == grandTotalCredit;

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(title: const Text('Trial Balance')),
      body: Column(
        children: [
          // The Balance Status Banner
          Container(
            padding: const EdgeInsets.all(16),
            color: isBalanced ? Colors.green[700] : Colors.red[700],
            width: double.infinity,
            child: Text(
              isBalanced ? '✓ BOOKS ARE PERFECTLY BALANCED' : '⚠ WARNING: BOOKS ARE OUT OF BALANCE',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ),
          
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Card(
                elevation: 3,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header Row
                      Row(
                        children: [
                          const Expanded(flex: 3, child: Text('Account', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                          Expanded(flex: 1, child: Text('Debit', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.grey[700]))),
                          Expanded(flex: 1, child: Text('Credit', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.grey[700]))),
                        ],
                      ),
                      const Divider(thickness: 2),
                      
                      // Account Rows
                      ..._accounts.map((acc) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(flex: 3, child: Text('${acc['account_code']} - ${acc['account_name']}', style: const TextStyle(fontSize: 15))),
                            Expanded(flex: 1, child: Text(acc['total_debit'] > 0 ? '${acc['total_debit']}' : '-', textAlign: TextAlign.right, style: const TextStyle(fontSize: 15, color: Colors.green))),
                            Expanded(flex: 1, child: Text(acc['total_credit'] > 0 ? '${acc['total_credit']}' : '-', textAlign: TextAlign.right, style: const TextStyle(fontSize: 15, color: Colors.red))),
                          ],
                        ),
                      )),
                      
                      const SizedBox(height: 10),
                      const Divider(thickness: 2),
                      
                      // Grand Totals Row
                      Row(
                        children: [
                          const Expanded(flex: 3, child: Text('GRAND TOTAL', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                          Expanded(flex: 1, child: Text('$grandTotalDebit', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.green))),
                          Expanded(flex: 1, child: Text('$grandTotalCredit', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.red))),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}