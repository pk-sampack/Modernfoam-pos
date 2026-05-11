// lib/screens/inventory_ledger.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../models.dart';
import '../utils.dart';

class InventoryLedgerScreen extends StatefulWidget {
  final Product product;
  const InventoryLedgerScreen({super.key, required this.product});

  @override
  State<InventoryLedgerScreen> createState() => _InventoryLedgerScreenState();
}

class _InventoryLedgerScreenState extends State<InventoryLedgerScreen> {
  List<InventoryMovement> _movements = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/inventory/${widget.product.id}/ledger'));
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _movements = (json.decode(res.body)['data'] as List)
              .map((j) => InventoryMovement.fromJson(j))
              .toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.product.sku} - Stock Ledger'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _movements.isEmpty
              ? const Center(child: Text('No movements found.'))
              : ListView.builder(
                  itemCount: _movements.length,
                  itemBuilder: (context, index) {
                    final m = _movements[index];
                    final isPositive = m.qtyChange > 0;
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isPositive ? Colors.green[50] : Colors.red[50],
                          child: Icon(
                            isPositive ? Icons.add : Icons.remove,
                            color: isPositive ? Colors.green : Colors.red,
                          ),
                        ),
                        title: Text(m.description),
                        subtitle: Text('${m.date} | Type: ${m.type.toUpperCase()}'),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${isPositive ? "+" : ""}${m.qtyChange}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: isPositive ? Colors.green : Colors.red,
                              ),
                            ),
                            Text(
                              'Bal: ${m.balanceAfter}',
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
