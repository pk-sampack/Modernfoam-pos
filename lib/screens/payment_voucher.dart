// lib/screens/payment_voucher.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';
import '../models.dart';

class PaymentVoucherScreen extends StatefulWidget {
  const PaymentVoucherScreen({super.key});
  @override State<PaymentVoucherScreen> createState() => _PaymentVoucherScreenState();
}

class _PaymentVoucherScreenState extends State<PaymentVoucherScreen> {
  final _dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  final _amountCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  Customer? _selectedCustomer;
  String _paymentMethod = 'Cash';
  bool _saving = false;

  Future<void> _save() async {
    if (_amountCtrl.text.isEmpty) {
      showSnack(context, 'Enter amount.', color: Colors.red); return;
    }
    if (_selectedCustomer == null) {
      showSnack(context, 'Select a customer.', color: Colors.red); return;
    }
    setState(() => _saving = true);
    try {
      final res = await http.post(
        Uri.parse('$kApiUrl/api/payment-vouchers'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'date': _dateCtrl.text,
          'customer_id': _selectedCustomer?.id,
          'customer_name': _selectedCustomer?.name ?? '',
          'amount': int.tryParse(_amountCtrl.text) ?? 0,
          'payment_method': _paymentMethod,
          'reference_no': _refCtrl.text,
          'description': _descCtrl.text,
          'created_by': AppSession.userId,
        }),
      );
      if (res.statusCode == 200 && mounted) {
        final data = json.decode(res.body);
        showDialog(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Voucher Created'),
            content: Text('Voucher No: ${data['voucher_no']}\nAmount: PKR ${_amountCtrl.text}'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pop(context);
                },
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    } finally { setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Payment Voucher')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        TextField(controller: _dateCtrl, decoration: kField('Date', icon: Icons.calendar_today)),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () async {
            final c = await showCustomerPicker(context);
            if (c != null) setState(() => _selectedCustomer = c);
          },
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border.all(color: _selectedCustomer != null ? kGreen : Colors.grey[300]!),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(children: [
              Icon(Icons.person, color: _selectedCustomer != null ? kGreen : Colors.grey),
              const SizedBox(width: 10),
              Expanded(child: Text(_selectedCustomer?.name ?? 'Select Customer')),
              const Icon(Icons.arrow_drop_down),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amountCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: kField('Amount (PKR)', icon: Icons.money),
        ),
        const SizedBox(height: 12),
        Row(children: ['Cash', 'Bank', 'Cheque'].map((m) => Expanded(child: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            label: Text(m),
            selected: _paymentMethod == m,
            selectedColor: kGreen,
            onSelected: (_) => setState(() => _paymentMethod = m),
          ),
        ))).toList()),
        const SizedBox(height: 12),
        TextField(controller: _refCtrl, decoration: kField('Reference No (optional)', icon: Icons.receipt)),
        const SizedBox(height: 12),
        TextField(controller: _descCtrl, maxLines: 2, decoration: kField('Description (optional)', icon: Icons.note)),
        const SizedBox(height: 24),
        _saving ? const Center(child: CircularProgressIndicator()) : greenBtn('Create Voucher', _save, icon: Icons.receipt_long),
      ]),
    ),
  );
}