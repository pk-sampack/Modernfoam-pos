// lib/screens/transfer_money.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';

class TransferMoneyScreen extends StatefulWidget {
  const TransferMoneyScreen({super.key});
  @override State<TransferMoneyScreen> createState() => _TransferMoneyScreenState();
}

class _TransferMoneyScreenState extends State<TransferMoneyScreen> {
  final _amtCtrl = TextEditingController();
  final _descCtrl = TextEditingController(text: 'Cash Deposit to Bank');
  
  List<dynamic> _accounts = [];
  int? _fromId;
  int? _toId;
  bool _loading = true;

  @override void initState() { super.initState(); _fetchAccounts(); }

  Future<void> _fetchAccounts() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/expenses/form-data'));
      if (res.statusCode == 200) {
        final data = json.decode(res.body)['payment_accounts'];
        setState(() {
          _accounts = data;
          if (_accounts.length >= 2) {
            _fromId = _accounts.firstWhere((a) => a['account_name'].toString().toLowerCase().contains('cash'))['id'];
            _toId = _accounts.firstWhere((a) => a['account_name'].toString().toLowerCase().contains('bank'))['id'];
          }
          _loading = false;
        });
      }
    } catch (e) { setState(() => _loading = false); }
  }

  Future<void> _submit() async {
    final amt = int.tryParse(_amtCtrl.text) ?? 0;
    if (amt <= 0 || _fromId == null || _toId == null || _fromId == _toId) {
      showSnack(context, 'Please select different accounts and a valid amount.', color: Colors.red);
      return;
    }

    final res = await http.post(
      Uri.parse('$kApiUrl/api/accounting/transfer'),
      headers: {'Content-Type': 'application/json'},
      body: json.encode({
        'amount': amt,
        'from_account_id': _fromId,
        'to_account_id': _toId,
        'description': _descCtrl.text,
        'date': DateTime.now().toString().substring(0, 10),
      }),
    );

    if (res.statusCode == 200 && mounted) {
      showSnack(context, 'Transfer Successful!');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transfer Money')),
      body: _loading 
        ? const Center(child: CircularProgressIndicator())
        : Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              const Icon(Icons.swap_horizontal_circle, size: 80, color: Colors.blueGrey),
              const SizedBox(height: 20),
              TextField(controller: _amtCtrl, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: kField('Amount to Transfer')),
              const SizedBox(height: 15),
              DropdownButtonFormField<int>(
                initialValue: _fromId,
                decoration: kField('From Account (Source)'),
                items: _accounts.map((a) => DropdownMenuItem<int>(value: a['id'], child: Text(a['account_name']))).toList(),
                onChanged: (v) => setState(() => _fromId = v),
              ),
              const SizedBox(height: 15),
              const Icon(Icons.arrow_downward, color: Colors.grey),
              const SizedBox(height: 15),
              DropdownButtonFormField<int>(
                initialValue: _toId,
                decoration: kField('To Account (Destination)'),
                items: _accounts.map((a) => DropdownMenuItem<int>(value: a['id'], child: Text(a['account_name']))).toList(),
                onChanged: (v) => setState(() => _toId = v),
              ),
              const SizedBox(height: 25),
              greenBtn('Confirm Transfer', _submit, icon: Icons.check_circle),
            ]),
          ),
    );
  }
}
