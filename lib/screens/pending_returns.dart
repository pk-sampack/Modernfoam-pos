// lib/screens/pending_returns.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';

class PendingReturnsScreen extends StatefulWidget {
  const PendingReturnsScreen({super.key});
  @override State<PendingReturnsScreen> createState() => _PendingReturnsScreenState();
}

class _PendingReturnsScreenState extends State<PendingReturnsScreen> {
  List<dynamic> _pendingReturns = [];
  bool _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/pending-returns'));
      if (res.statusCode == 200) {
        setState(() {
          _pendingReturns = json.decode(res.body)['data'] ?? [];
          _loading = false;
        });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  Future<void> _approve(int id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Approve Return'),
        content: const Text('Approve this return? Inventory will be restocked.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kGreen),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve', style: TextStyle(color: Colors.white))),
        ],
      ));
    if (ok != true) return;

    try {
      final res = await http.post(
        Uri.parse('$kApiUrl/api/pending-returns/$id/approve'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'approved_by': AppSession.userId}),
      );
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Return approved and processed.');
        _fetch();
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    }
  }

  Future<void> _reject(int id) async {
    try {
      final res = await http.post(
        Uri.parse('$kApiUrl/api/pending-returns/$id/reject'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'approved_by': AppSession.userId}),
      );
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Return rejected.');
        _fetch();
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pending Return Approvals')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _pendingReturns.isEmpty
            ? Center(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.check_circle, size: 72, color: Colors.green[200]),
                  const SizedBox(height: 16),
                  const Text('No pending returns', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ]))
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: _pendingReturns.length,
                itemBuilder: (_, i) {
                  final r = _pendingReturns[i];
                  List items = [];
                  try {
                    final itemsData = r['return_items'];
                    if (itemsData is String) {
                      items = json.decode(itemsData);
                    } else if (itemsData is List) {
                      items = itemsData;
                    }
                  } catch (_) {}
                  
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          CircleAvatar(backgroundColor: Colors.orange[50],
                            child: Text('#${r['original_sale_id']}', style: TextStyle(color: Colors.orange[800]))),
                          const SizedBox(width: 12),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Sale #${r['original_sale_id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text('Requested by: ${r['created_by_name']}', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                          ])),
                          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: Colors.orange[50], borderRadius: BorderRadius.circular(8)),
                            child: Text('PKR ${r['refund_total']}', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange[800]))),
                        ]),
                        const Divider(height: 20),
                        ...items.map<Widget>((item) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(children: [
                            Expanded(child: Text(item['product_desc'] ?? '', style: const TextStyle(fontSize: 13))),
                            Text('${item['qty']} x PKR ${item['effective_price']} = PKR ${item['effective_price'] * item['qty']}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ]),
                        )),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: ElevatedButton.icon(
                            icon: const Icon(Icons.check_circle, color: Colors.white),
                            label: const Text('Approve', style: TextStyle(color: Colors.white)),
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                            onPressed: () => _approve(r['id']),
                          )),
                          const SizedBox(width: 10),
                          Expanded(child: OutlinedButton.icon(
                            icon: const Icon(Icons.cancel, color: Colors.red),
                            label: const Text('Reject', style: TextStyle(color: Colors.red)),
                            style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.red)),
                            onPressed: () => _reject(r['id']),
                          )),
                        ]),
                      ]),
                    ),
                  );
                }),
  );
}