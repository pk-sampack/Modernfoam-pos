// lib/screens/warehouses.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../models.dart';
import '../utils.dart';

class WarehousesScreen extends StatefulWidget {
  const WarehousesScreen({super.key});
  @override State<WarehousesScreen> createState() => _WarehousesScreenState();
}

class _WarehousesScreenState extends State<WarehousesScreen> {
  List<Warehouse> _warehouses = [];
  bool _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/warehouses'));
      if (res.statusCode == 200) {
        setState(() {
          _warehouses = (json.decode(res.body)['data'] as List)
              .map((j) => Warehouse.fromJson(j)).toList();
          _loading = false;
        });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  void _add() {
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Warehouse'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nameCtrl, decoration: kField('Warehouse Name')),
          const SizedBox(height: 10),
          TextField(controller: addrCtrl, decoration: kField('Address')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final res = await http.post(Uri.parse('$kApiUrl/api/warehouses'),
                headers: {'Content-Type': 'application/json'},
                body: json.encode({'name': nameCtrl.text, 'address': addrCtrl.text}));
              if (res.statusCode == 200) {
                _fetch();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Warehouses')),
    floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.add)),
    body: _loading ? const Center(child: CircularProgressIndicator()) : ListView.builder(
      itemCount: _warehouses.length,
      itemBuilder: (_, i) {
        final w = _warehouses[i];
        return ListTile(
          leading: const Icon(Icons.warehouse, color: Colors.indigo),
          title: Text(w.name, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(w.address),
          trailing: IconButton(icon: const Icon(Icons.swap_horiz), 
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockTransferScreen(warehouse: w))),
            tooltip: 'Stock Transfer',
          ),
        );
      },
    ),
  );
}

class StockTransferScreen extends StatefulWidget {
  final Warehouse warehouse;
  const StockTransferScreen({super.key, required this.warehouse});
  @override State<StockTransferScreen> createState() => _StockTransferScreenState();
}

class _StockTransferScreenState extends State<StockTransferScreen> {
  List<Product> _inventory = [];
  List<Warehouse> _warehouses = [];
  Product? _selectedProduct;
  Warehouse? _targetWarehouse;
  final _qtyCtrl = TextEditingController();
  bool _saving = false;

  @override void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final invRes = await http.get(Uri.parse('$kApiUrl/api/inventory?warehouse_id=${widget.warehouse.id}'));
      final whRes = await http.get(Uri.parse('$kApiUrl/api/warehouses'));
      if (invRes.statusCode == 200 && whRes.statusCode == 200) {
        setState(() {
          _inventory = (json.decode(invRes.body)['data'] as List).map((j) => Product.fromJson(j)).where((p) => p.quantity > 0).toList();
          _warehouses = (json.decode(whRes.body)['data'] as List).map((j) => Warehouse.fromJson(j)).where((w) => w.id != widget.warehouse.id).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _transfer() async {
    if (_selectedProduct == null || _targetWarehouse == null || _qtyCtrl.text.isEmpty) return;
    final qty = double.tryParse(_qtyCtrl.text) ?? 0;
    if (qty <= 0 || qty > _selectedProduct!.quantity) {
      showSnack(context, 'Invalid quantity', color: Colors.red);
      return;
    }

    setState(() => _saving = true);
    try {
      final res = await http.post(Uri.parse('$kApiUrl/api/inventory/transfer'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'product_id': _selectedProduct!.id,
          'from_warehouse_id': widget.warehouse.id,
          'to_warehouse_id': _targetWarehouse!.id,
          'qty': qty,
          'created_by': AppSession.userId,
        }));
      if (res.statusCode == 200) {
        showSnack(context, 'Transfer successful!');
        if (context.mounted) Navigator.pop(context);
      } else {
        showSnack(context, 'Error: ${res.body}', color: Colors.red);
      }
    } catch (e) { showSnack(context, 'Error: $e', color: Colors.red); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Transfer from ${widget.warehouse.name}')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      DropdownButtonFormField<Product>(
        value: _selectedProduct,
        decoration: kField('Select Product', icon: Icons.inventory),
        items: _inventory.map((p) => DropdownMenuItem(value: p, child: Text('${p.name} (${p.quantity} available)'))).toList(),
        onChanged: (v) => setState(() => _selectedProduct = v),
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<Warehouse>(
        value: _targetWarehouse,
        decoration: kField('Target Warehouse', icon: Icons.location_on),
        items: _warehouses.map((w) => DropdownMenuItem(value: w, child: Text(w.name))).toList(),
        onChanged: (v) => setState(() => _targetWarehouse = v),
      ),
      const SizedBox(height: 16),
      TextField(controller: _qtyCtrl, decoration: kField('Quantity to Transfer', icon: Icons.numbers), keyboardType: TextInputType.number),
      const SizedBox(height: 24),
      _saving ? const Center(child: CircularProgressIndicator()) : ElevatedButton.icon(
        icon: const Icon(Icons.send, color: Colors.white),
        label: const Text('Execute Transfer', style: TextStyle(color: Colors.white, fontSize: 16)),
        style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        onPressed: _transfer,
      ),
    ]),
  );
}
