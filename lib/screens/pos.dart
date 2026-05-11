// lib/screens/pos.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models.dart';
import '../utils.dart';
import 'customers.dart';

// ═══════════════════════════════════════════════════════════════
// POS SCREEN
// ═══════════════════════════════════════════════════════════════
class POSScreen extends StatefulWidget {
  const POSScreen({super.key});
  @override
  State<POSScreen> createState() => _POSScreenState();
}

class _POSScreenState extends State<POSScreen> {
  String _cat = 'All', _type = 'All', _q = '';
  bool _loading = true;
  List<Product> _inventory = [];
  List<Warehouse> _warehouses = [];
  int _selectedWarehouseId = 1;
  final List<Map<String, dynamic>> _cart = [];

  @override
  void initState() {
    super.initState();
    _fetchWarehouses();
    _fetch();
  }

  Future<void> _fetchWarehouses() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/warehouses'));
      if (res.statusCode == 200) {
        setState(() {
          _warehouses = (json.decode(res.body)['data'] as List)
              .map((j) => Warehouse.fromJson(j))
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _fetch() async {
    if (!mounted) return;
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/inventory?warehouse_id=$_selectedWarehouseId'));
      if (!mounted) return;
      if (res.statusCode == 200) {
        setState(() {
          _inventory = (json.decode(res.body)['data'] as List)
              .map((j) => Product.fromJson(j))
              .toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Product> get _filtered => _inventory.where((p) {
        final mc = _cat == 'All' || p.category == _cat;
        final mt = _type == 'All' || p.itemType == _type;
        final ms = p.name.toLowerCase().contains(_q.toLowerCase()) ||
            p.sku.toLowerCase().contains(_q.toLowerCase()) ||
            (p.barcode ?? '').toLowerCase().contains(_q.toLowerCase()) ||
            p.category.toLowerCase().contains(_q.toLowerCase()) ||
            p.itemType.toLowerCase().contains(_q.toLowerCase()) ||
            p.size.toLowerCase().contains(_q.toLowerCase()) ||
            p.thickness.toLowerCase().contains(_q.toLowerCase());
        return mc && mt && ms && p.quantity > 0;
      }).toList();

  List<String> get _cats => [
        'All',
        ..._inventory.map((p) => p.category).toSet()
          ..removeWhere((c) => c.isEmpty)
      ];

  List<String> get _types {
    final source = _cat == 'All'
        ? _inventory
        : _inventory.where((p) => p.category == _cat);
    return [
      'All',
      ...source.map((p) => p.itemType).toSet()..removeWhere((c) => c.isEmpty)
    ];
  }

  void _add(Product p) {
    _showQtyDialog(p);
  }

  void _showQtyDialog(Product p) {
    final qtyCtrl = TextEditingController(text: '1');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p.name,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${p.size} ${p.thickness}'.trim(),
                style: TextStyle(color: Colors.grey[600])),
            const SizedBox(height: 4),
            Text(
              'Available: ${p.allowDecimal ? p.quantity.toStringAsFixed(2) : p.quantity.toStringAsFixed(0)}',
              style: TextStyle(color: Colors.grey[500], fontSize: 12),
            ),
            const SizedBox(height: 4),
            Text('Price: PKR ${p.price}',
                style: const TextStyle(
                    fontWeight: FontWeight.bold, color: kGreen)),
            if (!p.allowDecimal)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('⚠ Whole items only (mattress, etc.)',
                    style: TextStyle(color: Colors.orange, fontSize: 11)),
              ),
            if (p.allowDecimal)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('✓ Decimal allowed (foam sheets, etc.)',
                    style: TextStyle(color: Colors.green, fontSize: 11)),
              ),
            const SizedBox(height: 16),
            TextField(
              controller: qtyCtrl,
              autofocus: true,
              keyboardType: p.allowDecimal
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.number,
              inputFormatters: p.allowDecimal
                  ? [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'))
                    ]
                  : [FilteringTextInputFormatter.digitsOnly],
              decoration: kField(p.allowDecimal
                  ? 'Quantity (e.g. 1, 1.5, 2.25)'
                  : 'Quantity (whole numbers only)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kGreen),
            onPressed: () {
              final qty = double.tryParse(qtyCtrl.text);
              if (qty == null || qty <= 0) {
                showSnack(context, 'Enter a valid quantity', color: Colors.red);
                return;
              }
              if (!p.allowDecimal && qty != qty.roundToDouble()) {
                showSnack(context, 'This item only accepts whole numbers',
                    color: Colors.red);
                return;
              }
              if (qty > p.quantity) {
                showSnack(context,
                    'Not enough stock! Max: ${p.allowDecimal ? p.quantity.toStringAsFixed(2) : p.quantity.toStringAsFixed(0)}',
                    color: Colors.red);
                return;
              }
              Navigator.pop(ctx);
              _addToCart(p, qty);
            },
            child: const Text('Add to Cart',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _addToCart(Product p, double qty) {
    setState(() {
      final i = _cart.indexWhere((x) => (x['product'] as Product).id == p.id);
      if (i != -1) {
        final currentQty = _cart[i]['qty'] as double;
        final newQty = currentQty + qty;
        if (newQty <= p.quantity) {
          _cart[i]['qty'] =
              double.parse(newQty.toStringAsFixed(p.allowDecimal ? 2 : 0));
        } else {
          showSnack(context,
              'Not enough stock! Max additional: ${p.allowDecimal ? (p.quantity - currentQty).toStringAsFixed(2) : (p.quantity - currentQty).toStringAsFixed(0)}',
              color: Colors.red);
        }
      } else {
        _cart.add({
          'product': p,
          'qty': double.parse(qty.toStringAsFixed(p.allowDecimal ? 2 : 0))
        });
        showSnack(context,
            '${p.name} added! (x${p.allowDecimal ? qty.toStringAsFixed(2) : qty.toStringAsFixed(0)})');
      }
    });
  }

  String _totalDisplay() {
    final t = _cart.fold(0.0,
        (s, i) => s + (i['product'] as Product).price * (i['qty'] as double));
    return t.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final list = _filtered;
    return Scaffold(
      appBar: AppBar(title: const Text('POS — New Sale'), actions: [
        if (_cart.isNotEmpty)
          TextButton.icon(
            icon: const Icon(Icons.shopping_cart, color: Colors.white),
            label: Text('${_cart.length}',
                style: const TextStyle(color: Colors.white)),
            onPressed: _showCart,
          ),
        if (_warehouses.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: DropdownButton<int>(
              value: _selectedWarehouseId,
              dropdownColor: Colors.indigo[800],
              style: const TextStyle(color: Colors.white, fontSize: 13),
              underline: const SizedBox(),
              items: _warehouses
                  .map((w) => DropdownMenuItem(
                        value: w.id,
                        child: Text(w.name),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _selectedWarehouseId = v;
                    _loading = true;
                  });
                  _fetch();
                }
              },
            ),
          ),
        IconButton(
          icon: const Icon(Icons.assignment_return, color: Colors.white),
          tooltip: 'Sale Return',
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const SaleReturnScreen())),
        ),
      ]),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: kField('🔍 Search product...').copyWith(
                  filled: true,
                  fillColor: Colors.grey[100],
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none)),
            )),
        SizedBox(
            height: 48,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _cats.length,
              itemBuilder: (_, i) {
                final c = _cats[i];
                final sel = _cat == c;
                return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                        label: Text(c),
                        selected: sel,
                        selectedColor: kGreen,
                        labelStyle: TextStyle(
                            color: sel ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.w600),
                        onSelected: (_) => setState(() {
                              _cat = c;
                              _type = 'All';
                            })));
              },
            )),
        SizedBox(
            height: 42,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _types.length,
              itemBuilder: (_, i) {
                final t = _types[i];
                final sel = _type == t;
                return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                        label: Text(t),
                        selected: sel,
                        selectedColor: Colors.indigo,
                        labelStyle: TextStyle(
                            color: sel ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.w600),
                        onSelected: (_) => setState(() => _type = t)));
              },
            )),
        const SizedBox(height: 6),
        Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text('No items found or in stock.',
                        style: TextStyle(color: Colors.grey)))
                : GridView.builder(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 180,
                            childAspectRatio: 1.0,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      return InkWell(
                          onTap: () => _add(p),
                          child: Card(
                              elevation: 2,
                              color: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(p.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13),
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis),
                                        const SizedBox(height: 2),
                                        Text(p.sku,
                                            style: TextStyle(
                                                color: Colors.grey[500],
                                                fontSize: 9),
                                            textAlign: TextAlign.center,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis),
                                        Text(
                                            [p.size, p.thickness]
                                                .where((s) => s.isNotEmpty)
                                                .join(' · '),
                                            style: TextStyle(
                                                color: Colors.grey[600],
                                                fontSize: 10),
                                            textAlign: TextAlign.center),
                                        Text(
                                            'Qty: ${p.allowDecimal ? p.quantity.toStringAsFixed(2) : p.quantity.toStringAsFixed(0)}',
                                            style: TextStyle(
                                                color: Colors.grey[500],
                                                fontSize: 9)),
                                        if (!p.allowDecimal)
                                          Icon(Icons.crop_square,
                                              size: 10,
                                              color: Colors.orange[300]),
                                        if (p.allowDecimal)
                                          Icon(Icons.straighten,
                                              size: 10,
                                              color: Colors.green[400]),
                                        const Spacer(),
                                        Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 3),
                                            decoration: BoxDecoration(
                                                color: Colors.green[50],
                                                borderRadius:
                                                    BorderRadius.circular(6)),
                                            child: Text('PKR ${p.price}',
                                                style: const TextStyle(
                                                    color: kGreen,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 13))),
                                      ]))));
                    })),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 10,
                offset: const Offset(0, -4))
          ]),
          child: SafeArea(
              child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                  onTap: _cart.isEmpty ? null : _showCart,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_cart.length} items  •  tap to edit',
                            style: TextStyle(
                                color: Colors.blue[700],
                                fontSize: 13,
                                fontWeight: FontWeight.w600)),
                        Text('PKR ${_totalDisplay()}',
                            style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: kGreen)),
                      ])),
              ElevatedButton.icon(
                icon: const Icon(Icons.payment, color: Colors.white),
                label: const Text('Checkout',
                    style: TextStyle(color: Colors.white, fontSize: 17)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: kGreen,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12))),
                onPressed: _cart.isEmpty ? null : _openCheckout,
              ),
            ],
          )),
        ),
      ]),
    );
  }

  void _showCart() {
    showModalBottomSheet(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setM) => Container(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cart',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold)),
                      const Divider(),
                      Expanded(
                          child: _cart.isEmpty
                              ? const Center(child: Text('Cart is empty'))
                              : ListView.builder(
                                  itemCount: _cart.length,
                                  itemBuilder: (_, i) {
                                    final p = _cart[i]['product'] as Product;
                                    final q = _cart[i]['qty'] as double;
                                    final step = p.allowDecimal ? 0.25 : 1.0;
                                    final qtyDisplay = p.allowDecimal
                                        ? q.toStringAsFixed(2)
                                        : q.toStringAsFixed(0);
                                    return ListTile(
                                      title: Text('${p.name} ${p.size}'),
                                      subtitle: Text(
                                          'PKR ${(p.price * q).toStringAsFixed(0)}'),
                                      trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _qtyBtn(Icons.remove_circle_outline,
                                                Colors.orange, () {
                                              setM(() {
                                                if (q > step) {
                                                  _cart[i]['qty'] =
                                                      double.parse((q - step)
                                                          .toStringAsFixed(
                                                              p.allowDecimal
                                                                  ? 2
                                                                  : 0));
                                                } else {
                                                  _cart.removeAt(i);
                                                }
                                              });
                                              setState(() {});
                                            }),
                                            GestureDetector(
                                              onTap: () =>
                                                  _editCartQty(i, p, q, setM),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                decoration: BoxDecoration(
                                                  border: Border.all(
                                                      color: Colors.grey[300]!),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(qtyDisplay,
                                                    style: const TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.bold)),
                                              ),
                                            ),
                                            _qtyBtn(Icons.add_circle_outline,
                                                Colors.green, () {
                                              if (q + step <= p.quantity) {
                                                setM(() => _cart[i]['qty'] =
                                                    double.parse((q + step)
                                                        .toStringAsFixed(
                                                            p.allowDecimal
                                                                ? 2
                                                                : 0)));
                                                setState(() {});
                                              }
                                            }),
                                            IconButton(
                                                icon: const Icon(Icons.delete,
                                                    color: Colors.red),
                                                onPressed: () {
                                                  setM(() => _cart.removeAt(i));
                                                  setState(() {});
                                                }),
                                          ]),
                                    );
                                  })),
                      SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.red[100]),
                              onPressed: () {
                                setState(() => _cart.clear());
                                Navigator.pop(ctx);
                              },
                              child: const Text('Clear All',
                                  style: TextStyle(color: Colors.red)))),
                    ]))));
  }

  Widget _qtyBtn(IconData icon, Color color, VoidCallback onPressed) {
    return IconButton(
      icon: Icon(icon, color: color),
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    );
  }

  void _editCartQty(int index, Product p, double currentQty, StateSetter setM) {
    final qtyCtrl = TextEditingController(
      text: p.allowDecimal
          ? currentQty.toStringAsFixed(2)
          : currentQty.toStringAsFixed(0),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Quantity - ${p.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Available: ${p.allowDecimal ? p.quantity.toStringAsFixed(2) : p.quantity.toStringAsFixed(0)}',
              style: TextStyle(color: Colors.grey[500], fontSize: 12),
            ),
            if (!p.allowDecimal)
              const Text('⚠ Whole numbers only',
                  style: TextStyle(color: Colors.orange, fontSize: 11)),
            const SizedBox(height: 12),
            TextField(
              controller: qtyCtrl,
              autofocus: true,
              keyboardType: p.allowDecimal
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.number,
              inputFormatters: p.allowDecimal
                  ? [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'))
                    ]
                  : [FilteringTextInputFormatter.digitsOnly],
              decoration: kField('Quantity'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setM(() => _cart.removeAt(index));
              setState(() {});
            },
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kGreen),
            onPressed: () {
              final newQty = double.tryParse(qtyCtrl.text);
              if (newQty == null || newQty <= 0) {
                showSnack(context, 'Enter a valid quantity', color: Colors.red);
                return;
              }
              if (!p.allowDecimal && newQty != newQty.roundToDouble()) {
                showSnack(context, 'This item only accepts whole numbers',
                    color: Colors.red);
                return;
              }
              if (newQty > p.quantity) {
                showSnack(context,
                    'Not enough stock! Max: ${p.allowDecimal ? p.quantity.toStringAsFixed(2) : p.quantity.toStringAsFixed(0)}',
                    color: Colors.red);
                return;
              }
              Navigator.pop(ctx);
              setM(() => _cart[index]['qty'] =
                  double.parse(newQty.toStringAsFixed(p.allowDecimal ? 2 : 0)));
              setState(() {});
            },
            child: const Text('Update', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _openCheckout() {
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => CheckoutSheet(
              cart: _cart,
              apiUrl: kApiUrl,
              warehouseId: _selectedWarehouseId,
              onSuccess: (saleId, items, finalTotal, discAmt, taxAmt, carriage,
                  paidAmount, changeDue, customer, payType) {
                setState(() => _cart.clear());
                _fetch();
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ReceiptScreen(
                              saleId: saleId,
                              cartItems: items,
                               grandTotal: finalTotal,
                               discountAmount: discAmt,
                               carriageCharge: carriage,
                               paidAmount: paidAmount,
                               changeDue: changeDue,
                               customer: customer,
                               paymentType: payType,
                               taxAmount: taxAmt,
                             )));
              },
            ));
  }
}

// ═══════════════════════════════════════════════════════════════
// CHECKOUT SHEET
// ═══════════════════════════════════════════════════════════════
class CheckoutSheet extends StatefulWidget {
  final List<Map<String, dynamic>> cart;
  final String apiUrl;
  final Function(
          int, List<Map<String, dynamic>>, int, int, int, int, int, int, Customer?, String)
      onSuccess;
  final int warehouseId;
  const CheckoutSheet(
      {super.key,
      required this.cart,
      required this.apiUrl,
      required this.onSuccess,
      this.warehouseId = 1});
  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  String _discType = 'flat';
  String _payMethod = 'Cash';
  Customer? _customer;
  final _discCtrl = TextEditingController(text: '0');
  final _carriageCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController(text: '0');
  final _walkInPhoneCtrl = TextEditingController();
  bool _processing = false;

  late Map<int, int> _priceOverrides;
  late Map<int, TextEditingController> _priceCtrlMap;
  late Map<int, FocusNode> _priceFocusMap;

  @override
  void initState() {
    super.initState();
    _priceOverrides = {};
    _priceCtrlMap = {};
    _priceFocusMap = {};

    for (final c in widget.cart) {
      final p = c['product'] as Product;
      _priceOverrides[p.id] = p.price;
      _priceCtrlMap[p.id] = TextEditingController(text: '${p.price}');

      final fn = FocusNode();
      _priceFocusMap[p.id] = fn;
      fn.addListener(() {
        if (!fn.hasFocus) {
          final raw = int.tryParse(_priceCtrlMap[p.id]!.text) ?? p.price;
          if (raw < p.price) {
            setState(() => _priceOverrides[p.id] = p.price);
            _priceCtrlMap[p.id]!.text = '${p.price}';
            _priceCtrlMap[p.id]!.selection =
                TextSelection.collapsed(offset: '${p.price}'.length);
            if (mounted) {
              showSnack(context, 'Price cannot be below PKR ${p.price}',
                  color: Colors.orange);
            }
          } else {
            setState(() => _priceOverrides[p.id] = raw);
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _discCtrl.dispose();
    _carriageCtrl.dispose();
    _paidCtrl.dispose();
    _walkInPhoneCtrl.dispose();
    for (final c in _priceCtrlMap.values) {
      c.dispose();
    }
    for (final fn in _priceFocusMap.values) {
      fn.dispose();
    }
    super.dispose();
  }

  int effectivePrice(Product p) => _priceOverrides[p.id] ?? p.price;

  List<Map<String, dynamic>> _cartSnapshot() => widget.cart.map((c) {
        final p = c['product'] as Product;
        return {
          'product': p,
          'qty': c['qty'],
          'unit_price': effectivePrice(p),
          'product_desc': p.fullDescription,
        };
      }).toList();

  int get _subtotal => widget.cart.fold(0, (s, i) {
        final p = i['product'] as Product;
        final q = (i['qty'] as double);
        return s + (effectivePrice(p) * q).round();
      });

  int get _discAmt {
    final v = double.tryParse(_discCtrl.text) ?? 0;
    return _discType == 'percentage'
        ? ((_subtotal * v) / 100).round().clamp(0, _subtotal)
        : v.toInt().clamp(0, _subtotal);
  }

  int get _carriage => int.tryParse(_carriageCtrl.text) ?? 0;
  int get _taxAmt {
    double tax = 0;
    for (final c in widget.cart) {
      final p = c['product'] as Product;
      final q = c['qty'] as double;
      final ep = effectivePrice(p);
      tax += (ep * q * (p.taxRate) / 100.0);
    }
    return tax.round();
  }
  int get _final => _subtotal - _discAmt + _carriage + _taxAmt;
  int get _paid => int.tryParse(_paidCtrl.text) ?? 0;
  int get _change => (_paid - _final).clamp(0, 9999999);

  void _openCustomerPicker() async {
    final c = await showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, __) => const CustomerListScreen(isPicker: true),
      ),
    );
    if (c != null) {
      setState(() {
        _customer = c;
        _payMethod = 'Credit';
      });
    }
  }

  Future<void> _confirm() async {
    if (_payMethod == 'Credit' && _customer == null) {
      showSnack(context, 'Select a customer for credit sales.',
          color: Colors.red);
      return;
    }

    setState(() => _processing = true);
    try {
      final payload = <String, dynamic>{
        'customer_phone':
            _customer != null ? _customer!.phone : _walkInPhoneCtrl.text.trim(),
        'customer_id': _customer?.id,
        'discount_type': _discType,
        'discount_value': double.tryParse(_discCtrl.text) ?? 0,
        'carriage_charge': _carriage,
        'payment_method': _payMethod,
        'payment_type': _payMethod,
        'warehouse_id': widget.warehouseId,
        'paid_amount': _payMethod == 'Credit' ? 0 : _paid,
        'cart_items': widget.cart.map((c) {
          final p = c['product'] as Product;
          final q = c['qty'] as double;
          final ep = effectivePrice(p);
          return {
            'product_id': p.id,
            'product_desc': p.fullDescription,
            'unit_price': ep,
            'cost_price': p.costPrice,
            'qty': q,
            'subtotal': (ep * q).round(),
            'tax_rate': p.taxRate
          };
        }).toList(),
      };
      final res = await http.post(Uri.parse('${widget.apiUrl}/api/checkout'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode(payload));
      if (res.statusCode == 200) {
        final d = json.decode(res.body);
        final purchasedItems = _cartSnapshot();
        if (mounted) {
          Navigator.pop(context);
          widget.onSuccess(
              (d['sale_id'] as num).toInt(),
              purchasedItems,
               (d['final_total'] as num).toInt(),
               (d['discount_amount'] as num).toInt(),
               (d['tax_amount'] as num).toInt(),
               (d['carriage_charge'] as num).toInt(),
               _payMethod == 'Credit' ? 0 : _paid,
               _payMethod == 'Credit' ? 0 : _change,
               _customer,
               _payMethod);
        }
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Failed: $e', color: Colors.red);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  void _openEstimate() {
    final estimateNo = 'EST-${DateTime.now().millisecondsSinceEpoch}';
    Navigator.pop(context);
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ReceiptScreen(
                  saleId: 0,
                  cartItems: _cartSnapshot(),
                  grandTotal: _final,
                  discountAmount: _discAmt,
                  taxAmount: _taxAmt,
                  carriageCharge: _carriage,
                  paidAmount: 0,
                  changeDue: 0,
                  customer: _customer,
                  paymentType: 'Estimate',
                  isEstimate: true,
                  estimateNo: estimateNo,
                )));
  }

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20),
        child: SingleChildScrollView(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
                child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 14),
            const Text('Finalise Bill',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _openCustomerPicker,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color:
                        _customer != null ? Colors.indigo[50] : Colors.grey[50],
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: _customer != null
                            ? Colors.indigo
                            : Colors.grey[300]!)),
                child: Row(children: [
                  Icon(Icons.person,
                      color:
                          _customer != null ? Colors.indigo[700] : Colors.grey,
                      size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _customer == null
                          ? Text(
                              'Select Customer (optional — required for Credit)',
                              style: TextStyle(
                                  color: Colors.grey[600], fontSize: 13))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                  Text(_customer!.name,
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Colors.indigo[800])),
                                  Text(_customer!.phone,
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.indigo[600])),
                                ])),
                  if (_customer != null)
                    GestureDetector(
                        onTap: () => setState(() {
                              _customer = null;
                              _payMethod = 'Cash';
                            }),
                        child: Icon(Icons.close,
                            size: 18, color: Colors.indigo[400])),
                  if (_customer == null)
                    Icon(Icons.arrow_forward_ios,
                        size: 14, color: Colors.grey[400]),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            if (_customer == null) ...[
              TextField(
                controller: _walkInPhoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: kField('Walk-in Customer Mobile No. (Optional)',
                    icon: Icons.phone_android),
              ),
              const SizedBox(height: 14),
            ],
            ...widget.cart.map((c) {
              final p = c['product'] as Product;
              final q = c['qty'] as double;
              final ep = effectivePrice(p);
              final qtyDisplay =
                  p.allowDecimal ? q.toStringAsFixed(2) : q.toStringAsFixed(0);
              return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('${p.name} ${p.size}',
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                          Text('List: PKR ${p.price}',
                              style: TextStyle(
                                  fontSize: 10, color: Colors.grey[500])),
                        ])),
                    SizedBox(
                        width: 100,
                        child: TextField(
                          controller: _priceCtrlMap[p.id],
                          focusNode: _priceFocusMap[p.id],
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13),
                          decoration: InputDecoration(
                            prefixText: 'PKR ',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 8),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onChanged: (v) {
                            final raw = int.tryParse(v);
                            if (raw != null && raw >= p.price) {
                              _priceOverrides[p.id] = raw;
                            }
                            setState(() {});
                          },
                        )),
                    const SizedBox(width: 8),
                    SizedBox(
                        width: 72,
                        child: Text('${qtyDisplay}x\nPKR ${(ep * q).round()}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12))),
                  ]));
            }),
            const Divider(height: 20),
            sectionTitle('Discount'),
            Row(children: [
              Expanded(
                  child: GestureDetector(
                      onTap: () => setState(() => _discType = 'flat'),
                      child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                              color: _discType == 'flat'
                                  ? kGreen
                                  : Colors.grey[100],
                              borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(10)),
                              border: Border.all(color: Colors.grey[300]!)),
                          child: Center(
                              child: Text('Flat (PKR)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: _discType == 'flat'
                                          ? Colors.white
                                          : Colors.black87)))))),
              Expanded(
                  child: GestureDetector(
                      onTap: () => setState(() => _discType = 'percentage'),
                      child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                              color: _discType == 'percentage'
                                  ? kGreen
                                  : Colors.grey[100],
                              borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(10)),
                              border: Border.all(color: Colors.grey[300]!)),
                          child: Center(
                              child: Text('Percentage (%)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: _discType == 'percentage'
                                          ? Colors.white
                                          : Colors.black87)))))),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _discCtrl,
              onChanged: (_) => setState(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
              ],
              decoration: kField(
                  _discType == 'flat'
                      ? 'Discount in PKR'
                      : 'Percentage e.g. 10',
                  icon: _discType == 'flat' ? Icons.money : Icons.percent),
            ),
            const SizedBox(height: 14),
            sectionTitle('Carriage / Delivery Charge'),
            TextField(
              controller: _carriageCtrl,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: kField('Carriage charge (0 if none)',
                  icon: Icons.local_shipping),
            ),
            const SizedBox(height: 14),
            sectionTitle('Payment Method'),
            Row(children: [
              _payMethodBtn('Cash', Icons.money, Colors.green),
              _payMethodBtn('Bank', Icons.account_balance, Colors.blue),
              _payMethodBtn('Split', Icons.compare_arrows, Colors.purple),
              _payMethodBtn('Credit', Icons.credit_score, Colors.orange,
                  disabled: _customer == null),
            ]),
            if (_payMethod == 'Credit' && _customer == null)
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('⚠️ Select a customer above to use Credit.',
                      style:
                          TextStyle(color: Colors.orange[700], fontSize: 12))),
            const SizedBox(height: 10),
            if (_payMethod != 'Credit') ...[
              TextField(
                controller: _paidCtrl,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: kField('Amount received from customer',
                    icon: Icons.payments),
              ),
              if (_paid >= _final && _paid > 0) ...[
                const SizedBox(height: 8),
                Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: Colors.blue[50],
                        borderRadius: BorderRadius.circular(10)),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Change to return:',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Text('PKR $_change',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blue,
                                  fontSize: 18)),
                        ])),
              ],
              const SizedBox(height: 10),
            ] else ...[
              Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.orange[50],
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.orange[200]!)),
                  child: Row(children: [
                    Icon(Icons.info_outline,
                        color: Colors.orange[700], size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(
                            'PKR $_final will be added to ${_customer?.name ?? "customer"}\'s outstanding balance.',
                            style: TextStyle(
                                color: Colors.orange[800], fontSize: 12))),
                  ])),
              const SizedBox(height: 10),
            ],
            Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey[200]!)),
                child: Column(children: [
                  _row('Subtotal', 'PKR $_subtotal', Colors.black87),
                  if (_discAmt > 0)
                    _row('Discount', '- PKR $_discAmt', Colors.orange[700]!),
                  if (_taxAmt > 0)
                    _row('Sales Tax', '+ PKR $_taxAmt', Colors.deepPurple[700]!),
                  if (_carriage > 0)
                    _row('Carriage', '+ PKR $_carriage', Colors.blue[700]!),
                  const Divider(height: 14),
                  _row('FINAL TOTAL', 'PKR $_final', kGreen,
                      bold: true, size: 18),
                ])),
            const SizedBox(height: 16),
            if (!_processing) ...[
              SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.request_quote),
                    label: const Text('Create Estimate / Quotation'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.blue[800],
                        side: BorderSide(color: Colors.blue[700]!),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10))),
                    onPressed: _openEstimate,
                  )),
              const SizedBox(height: 10),
            ],
            _processing
                ? const Center(child: CircularProgressIndicator())
                : greenBtn(
                    _payMethod == 'Credit'
                        ? 'Confirm Credit Sale  —  PKR $_final'
                        : 'Confirm & Checkout  —  PKR $_final',
                    _confirm,
                    icon: _payMethod == 'Credit'
                        ? Icons.credit_score
                        : Icons.check_circle,
                    color: _payMethod == 'Credit' ? Colors.orange[700] : kGreen,
                  ),
          ],
        )),
      );

  Widget _payMethodBtn(String m, IconData icon, MaterialColor mc,
      {bool disabled = false}) {
    final sel = _payMethod == m;
    return Expanded(
        child: Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
          onTap: disabled ? null : () => setState(() => _payMethod = m),
          child: Opacity(
              opacity: disabled ? 0.4 : 1,
              child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                      color: sel ? mc : Colors.grey[100],
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey[300]!)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon,
                        color: sel ? Colors.white : Colors.black54, size: 18),
                    const SizedBox(height: 2),
                    Text(m,
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                            color: sel ? Colors.white : Colors.black87)),
                  ])))),
    ));
  }

  Widget _row(String l, String v, Color c,
          {bool bold = false, double size = 14}) =>
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(l,
                style: TextStyle(
                    fontSize: size,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
            Text(v,
                style: TextStyle(
                    fontSize: size,
                    color: c,
                    fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
          ]));
}

// ═══════════════════════════════════════════════════════════════
// RECEIPT SCREEN - WITH DISCLAIMER
// ═══════════════════════════════════════════════════════════════
class ReceiptScreen extends StatelessWidget {
  final int saleId, grandTotal, discountAmount, carriageCharge;
  final int paidAmount, changeDue;
  final List<Map<String, dynamic>> cartItems;
  final Customer? customer;
  final String paymentType;
  final bool isEstimate;
  final int taxAmount;
  final String? estimateNo;

  const ReceiptScreen(
      {super.key,
      required this.saleId,
      required this.cartItems,
      required this.grandTotal,
      required this.discountAmount,
      required this.carriageCharge,
      this.paidAmount = 0,
      this.changeDue = 0,
      this.customer,
      this.paymentType = 'Cash',
      this.isEstimate = false,
      this.taxAmount = 0,
      this.estimateNo});

  String get _docName => isEstimate ? 'Estimate' : 'Receipt';
  String get _docNo => isEstimate ? (estimateNo ?? 'EST') : '$saleId';
  String get _invoiceFileName =>
      '${_docName}_${_docNo.replaceAll(RegExp(r"[^A-Za-z0-9_-]+"), "_")}.pdf';
  int get _balanceDue => paymentType == 'Credit' ? grandTotal : 0;

  int _unitPrice(Map<String, dynamic> item) =>
      ((item['unit_price'] as num?)?.toInt()) ??
      (item['product'] as Product).price;

  String _itemTitle(Map<String, dynamic> item) {
    final desc = item['product_desc'] as String?;
    if (desc != null && desc.trim().isNotEmpty) {
      return desc.split('\n').first;
    }
    return (item['product'] as Product).title;
  }

  String _itemDetails(Map<String, dynamic> item) {
    final desc = item['product_desc'] as String?;
    if (desc != null && desc.trim().isNotEmpty) {
      final parts = desc.split('\n');
      return parts.length > 1 ? parts.skip(1).join(' | ') : '';
    }
    final parts = (item['product'] as Product).fullDescription.split('\n');
    return parts.length > 1 ? parts.skip(1).join(' | ') : '';
  }

  int get _sub => cartItems.fold(
      0,
      (s, i) => s + (_unitPrice(i) * (i['qty'] as double)).round());

  String get _ds {
    final d = DateTime.now();
    return '${d.day}/${d.month}/${d.year}  ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildDisclaimer() {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('DISCLAIMER',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey)),
          const SizedBox(height: 4),
          Text(
            'Warranty is limited to manufacturing defects only. '
            'The manufacturing company is solely responsible for all warranty claims. '
            'To claim warranty, the original purchase receipt and warranty card must be presented.',
            style: TextStyle(
                fontSize: 9, color: Colors.grey.shade600, height: 1.3),
          ),
        ],
      ),
    );
  }

  Future<void> _whatsApp(BuildContext ctx) async {
    final buf = StringBuffer()
      ..writeln('🛒 *MODERN FOAM CENTER*')
      ..writeln('📅 $_ds')
      ..writeln('🧾 $_docName #: $_docNo')
      ..writeln('─────────────────────');
    if (customer != null) {
      buf
        ..writeln('Customer: ${customer!.name}')
        ..writeln('Phone: ${customer!.phone}');
    }
    for (final c in cartItems) {
      final p = c['product'] as Product;
      final q = c['qty'] as double;
      final unitPrice = _unitPrice(c);
      final details = _itemDetails(c);
      final qtyDisplay =
          p.allowDecimal ? q.toStringAsFixed(2) : q.toStringAsFixed(0);
      buf.writeln(_itemTitle(c));
      if (details.isNotEmpty) {
        buf.writeln('  $details');
      }
      buf.writeln(
          '  ${qtyDisplay}x PKR $unitPrice  =  PKR ${(unitPrice * q).round()}');
    }
    buf.writeln('─────────────────────');
    if (discountAmount > 0) buf.writeln('🏷 Discount:  - PKR $discountAmount');
    if (carriageCharge > 0) buf.writeln('🚚 Carriage:  + PKR $carriageCharge');
    if (paymentType == 'Credit') {
      buf.writeln('💳 Credit Sale (balance added to account)');
    }
    if (isEstimate) {
      buf.writeln('Estimate only - stock and accounts are not affected.');
    }
    if (taxAmount > 0) buf.writeln('Tax: PKR $taxAmount');
    if (carriageCharge > 0) buf.writeln('Carriage: PKR $carriageCharge');
    buf
      ..writeln('💰 *TOTAL: PKR $grandTotal*')
      ..writeln(isEstimate ? 'Thank you.' : 'Thank you! 🙏')
      ..writeln('')
      ..writeln('📋 *DISCLAIMER:*')
      ..writeln('Warranty is limited to manufacturing defects only.')
      ..writeln(
          'The manufacturing company is solely responsible for all warranty claims.')
      ..writeln(
          'To claim warranty, the original purchase receipt and warranty card must be presented.');

    final enc = Uri.encodeComponent(buf.toString());
    
    // Clean phone number (remove non-digits, add country code if missing)
    String phone = customer?.phone.replaceAll(RegExp(r'\D'), '') ?? '';
    if (phone.isNotEmpty && !phone.startsWith('92') && phone.length == 10) {
      phone = '92$phone';
    } else if (phone.isNotEmpty && phone.startsWith('0') && phone.length == 11) {
      phone = '92${phone.substring(1)}';
    }

    final app = Uri.parse('whatsapp://send?phone=$phone&text=$enc');
    final web = Uri.parse('https://wa.me/$phone?text=$enc');

    if (await canLaunchUrl(app)) {
      await launchUrl(app);
    } else if (await canLaunchUrl(web)) {
      await launchUrl(web, mode: LaunchMode.externalApplication);
    } else if (ctx.mounted) {
      showSnack(ctx, 'WhatsApp not found.', color: Colors.red);
    }
  }

  pw.Document _buildSharePdf() {
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('MODERN FOAM CENTER',
                    style: pw.TextStyle(
                        fontSize: 20, fontWeight: pw.FontWeight.bold)),
                pw.Text('Point of Sale Invoice',
                    style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(_docName.toUpperCase(),
                    style: pw.TextStyle(
                        fontSize: 18, fontWeight: pw.FontWeight.bold)),
                pw.Text('No: $_docNo'),
                pw.Text('Date: $_ds'),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 18),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400, width: 0.5)),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                  child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                    pw.Text('Customer',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text(customer?.name ?? 'Walk-in Customer'),
                    if ((customer?.phone ?? '').trim().isNotEmpty)
                      pw.Text('Phone: ${customer!.phone}'),
                    if ((customer?.address ?? '').trim().isNotEmpty)
                      pw.Text('Address: ${customer!.address}'),
                  ])),
              pw.Expanded(
                  child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                    pw.Text('Payment',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('Method: $paymentType'),
                    if (!isEstimate && paymentType != 'Credit')
                      pw.Text('Paid: PKR $paidAmount'),
                    if (!isEstimate && paymentType != 'Credit')
                      pw.Text('Change: PKR $changeDue'),
                    if (_balanceDue > 0)
                      pw.Text('Balance Due: PKR $_balanceDue'),
                  ])),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.TableHelper.fromTextArray(
          headers: ['SKU', 'Description', 'Qty', 'Rate', 'Amount'],
          data: cartItems.map((c) {
            final p = c['product'] as Product;
            final q = c['qty'] as double;
            final unitPrice = _unitPrice(c);
            final qtyDisplay =
                p.allowDecimal ? q.toStringAsFixed(2) : q.toStringAsFixed(0);
            final details = _itemDetails(c);
            return [
              p.sku,
              details.isEmpty ? _itemTitle(c) : '${_itemTitle(c)}\n$details',
              qtyDisplay,
              'PKR $unitPrice',
              'PKR ${(unitPrice * q).round()}',
            ];
          }).toList(),
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 9),
          cellAlignment: pw.Alignment.centerLeft,
        ),
        pw.SizedBox(height: 14),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.SizedBox(
            width: 220,
            child: pw.Column(children: [
              _pdfTotalRow('Subtotal', 'PKR $_sub'),
              if (discountAmount > 0)
                _pdfTotalRow('Discount', '- PKR $discountAmount'),
              if (taxAmount > 0)
                _pdfTotalRow('Sales Tax', '+ PKR $taxAmount'),
              if (carriageCharge > 0)
                _pdfTotalRow('Carriage', '+ PKR $carriageCharge'),
              pw.Divider(),
              _pdfTotalRow('Grand Total', 'PKR $grandTotal', bold: true),
            ]),
          ),
        ),
        if (isEstimate) ...[
          pw.SizedBox(height: 10),
          pw.Text('Estimate only - stock and accounts are not affected.',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ],
        pw.Spacer(),
        pw.Divider(),
        pw.Text(
            'Warranty is limited to manufacturing defects only. The manufacturing company is solely responsible for all warranty claims. To claim warranty, the original purchase receipt and warranty card must be presented.',
            style: const pw.TextStyle(fontSize: 8)),
      ],
    ));
    return doc;
  }

  pw.Widget _pdfTotalRow(String label, String value, {bool bold = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(label,
                style: pw.TextStyle(
                    fontWeight:
                        bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
            pw.Text(value,
                style: pw.TextStyle(
                    fontWeight:
                        bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ],
        ),
      );

  Future<void> _sharePdf(BuildContext ctx) async {
    try {
      final bytes = await _buildSharePdf().save();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$_invoiceFileName');
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf')],
        text: 'Modern Foam Center $_docName #$_docNo',
        subject: 'Modern Foam Center $_docName #$_docNo',
      ));
    } catch (e) {
      if (ctx.mounted) {
        showSnack(ctx, 'Could not share PDF: $e', color: Colors.red);
      }
    }
  }

  Future<void> _printA4() async {
    final doc = _buildSharePdf();
    await Printing.layoutPdf(
        onLayout: (_) async => doc.save(), name: '${_docName}_${_docNo}_A4');
  }

  Future<void> _printThermal() async {
    final doc = pw.Document();
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80,
      margin: const pw.EdgeInsets.all(12),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Center(
              child: pw.Text('MODERN FOAM CENTER',
                  style: pw.TextStyle(
                      fontSize: 16, fontWeight: pw.FontWeight.bold))),
          pw.Center(
              child: pw.Text(_ds, style: const pw.TextStyle(fontSize: 10))),
          pw.Center(
              child: pw.Text('$_docName #: $_docNo',
                  style: const pw.TextStyle(fontSize: 10))),
          if (customer != null) ...[
            pw.SizedBox(height: 4),
            pw.Text('Customer: ${customer!.name}',
                style: pw.TextStyle(
                    fontSize: 10, fontWeight: pw.FontWeight.bold)),
            if (customer!.phone.trim().isNotEmpty)
              pw.Text('Phone: ${customer!.phone}',
                  style: const pw.TextStyle(fontSize: 9)),
          ],
          pw.Divider(thickness: 1),
          ...cartItems.map((c) {
            final p = c['product'] as Product;
            final q = c['qty'] as double;
            final unitPrice = _unitPrice(c);
            final details = _itemDetails(c);
            final qtyDisplay =
                p.allowDecimal ? q.toStringAsFixed(2) : q.toStringAsFixed(0);
            return pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(_itemTitle(c),
                        style: pw.TextStyle(
                            fontSize: 11, fontWeight: pw.FontWeight.bold)),
                    if (details.isNotEmpty)
                      pw.Text(details, style: const pw.TextStyle(fontSize: 8)),
                    pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('${qtyDisplay}x PKR $unitPrice',
                              style: const pw.TextStyle(fontSize: 10)),
                          pw.Text('PKR ${(unitPrice * q).round()}',
                              style: pw.TextStyle(
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold)),
                        ]),
                  ]),
            );
          }),
          pw.Divider(thickness: 1),
          if (discountAmount > 0)
            pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Discount', style: const pw.TextStyle(fontSize: 11)),
                  pw.Text('- PKR $discountAmount',
                      style: const pw.TextStyle(fontSize: 11)),
                ]),
           if (taxAmount > 0)
            pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Sales Tax', style: const pw.TextStyle(fontSize: 11)),
                  pw.Text('+ PKR $taxAmount',
                      style: const pw.TextStyle(fontSize: 11)),
                ]),
          if (carriageCharge > 0)
            pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Carriage (Outsourced)',
                      style: const pw.TextStyle(fontSize: 11)),
                  pw.Text('+ PKR $carriageCharge',
                      style: const pw.TextStyle(fontSize: 11)),
                ]),
          if (!isEstimate && paymentType != 'Credit')
            pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Paid', style: const pw.TextStyle(fontSize: 11)),
                  pw.Text('PKR $paidAmount',
                      style: const pw.TextStyle(fontSize: 11)),
                ]),
          if (!isEstimate && paymentType != 'Credit' && changeDue > 0)
            pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Change', style: const pw.TextStyle(fontSize: 11)),
                  pw.Text('PKR $changeDue',
                      style: const pw.TextStyle(fontSize: 11)),
                ]),
          pw.Divider(thickness: 1),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('GRAND TOTAL',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.Text('PKR $grandTotal',
                    style: pw.TextStyle(
                        fontSize: 13, fontWeight: pw.FontWeight.bold)),
              ]),
          if (paymentType == 'Credit')
            pw.Text('** Credit Sale **',
                style: const pw.TextStyle(fontSize: 10)),
          if (_balanceDue > 0)
            pw.Text('Balance Due: PKR $_balanceDue',
                style: pw.TextStyle(
                    fontSize: 10, fontWeight: pw.FontWeight.bold)),
          if (isEstimate)
            pw.Text('** Estimate only - stock and accounts are not affected **',
                style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(height: 10),
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 8),
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey600, width: 0.5)),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('DISCLAIMER',
                      style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.grey700)),
                  pw.SizedBox(height: 2),
                  pw.Text(
                      'Warranty is limited to manufacturing defects only. The manufacturing company is solely responsible for all warranty claims. To claim warranty, the original purchase receipt and warranty card must be presented.',
                      style:
                          pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
                ]),
          ),
          pw.SizedBox(height: 10),
          pw.Center(
              child: pw.Text(
                  isEstimate
                      ? 'Estimate prepared for customer.'
                      : 'Thank you for your purchase!',
                  style: const pw.TextStyle(fontSize: 10))),
        ],
      ),
    ));
    await Printing.layoutPdf(
        onLayout: (_) async => doc.save(), name: '${_docName}_${_docNo}_Thermal');
  }

  Widget _rr(String l, String v, Color c,
          {bool bold = false, double sz = 14}) =>
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(l,
                style: TextStyle(
                    fontSize: sz,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
            Text(v,
                style: TextStyle(
                    fontSize: sz,
                    color: c,
                    fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
          ]));

  @override
  Widget build(BuildContext ctx) => Scaffold(
        backgroundColor: Colors.grey[200],
        appBar: AppBar(
            title:
                Text(isEstimate ? 'Estimate / Quotation' : 'Transaction Complete'),
            automaticallyImplyLeading: false),
        body: SingleChildScrollView(
          child: Center(
            child: Container(
              width: 350,
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 10,
                      offset: const Offset(0, 5))
                ],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                    isEstimate
                        ? Icons.request_quote
                        : paymentType == 'Credit'
                            ? Icons.credit_score
                            : Icons.check_circle,
                    color: isEstimate
                        ? Colors.blue[700]
                        : paymentType == 'Credit'
                            ? Colors.orange
                            : Colors.green,
                    size: 60),
                const SizedBox(height: 10),
                const Text('MODERN FOAM CENTER',
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5)),
                Text(_ds,
                    style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                Text('$_docName #: $_docNo',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                if (customer != null) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: Colors.indigo[50],
                        borderRadius: BorderRadius.circular(6)),
                    child: Text('👤 ${customer!.name}',
                        style: TextStyle(
                            color: Colors.indigo[700],
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                  ),
                ],
                if (paymentType == 'Credit') ...[
                  const SizedBox(height: 4),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: Colors.orange[50],
                        borderRadius: BorderRadius.circular(6)),
                    child: Text('💳 Credit Sale — Added to account',
                        style:
                            TextStyle(color: Colors.orange[800], fontSize: 12)),
                  ),
                ],
                if (isEstimate) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: Colors.blue[50],
                        borderRadius: BorderRadius.circular(6)),
                    child: Text('Estimate only - stock not reduced',
                        style:
                            TextStyle(color: Colors.blue[800], fontSize: 12)),
                  ),
                ],
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(thickness: 2)),
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: cartItems.length,
                  itemBuilder: (_, i) {
                    final p = cartItems[i]['product'] as Product;
                    final q = cartItems[i]['qty'] as double;
                    final unitPrice = _unitPrice(cartItems[i]);
                    final details = _itemDetails(cartItems[i]);
                    final qtyDisplay = p.allowDecimal
                        ? q.toStringAsFixed(2)
                        : q.toStringAsFixed(0);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_itemTitle(cartItems[i]),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            if (details.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(details,
                                    style: TextStyle(
                                        color: Colors.grey[600],
                                        fontSize: 11)),
                              ),
                            const SizedBox(height: 3),
                            Row(children: [
                              Text('$qtyDisplay x PKR $unitPrice',
                                  style: TextStyle(
                                      color: Colors.grey[700], fontSize: 12)),
                              const Spacer(),
                              Text('PKR ${(unitPrice * q).round()}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                            ]),
                          ]),
                    );
                  },
                ),
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Divider()),
                _rr('Subtotal', 'PKR $_sub', Colors.black87),
                if (discountAmount > 0)
                  _rr('Discount', '- PKR $discountAmount', Colors.orange[700]!),
                if (taxAmount > 0)
                  _rr('Sales Tax', '+ PKR $taxAmount', Colors.deepPurple[700]!),
                if (carriageCharge > 0)
                  _rr('Carriage (Outsourced)', '+ PKR $carriageCharge',
                      Colors.blue[700]!),
                if (!isEstimate && paymentType != 'Credit')
                  _rr('Paid', 'PKR $paidAmount', Colors.black87),
                if (!isEstimate && paymentType != 'Credit' && changeDue > 0)
                  _rr('Change', 'PKR $changeDue', Colors.blue[700]!),
                if (_balanceDue > 0)
                  _rr('Balance Due', 'PKR $_balanceDue', Colors.red[700]!),
                const Divider(height: 14),
                _rr('GRAND TOTAL', 'PKR $grandTotal', kGreen,
                    bold: true, sz: 18),
                _buildDisclaimer(),
                const SizedBox(height: 24),
                SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.send, color: Colors.white),
                      label: const Text('Send via WhatsApp',
                          style: TextStyle(color: Colors.white, fontSize: 15)),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10))),
                      onPressed: () => _whatsApp(ctx),
                    )),
                const SizedBox(height: 10),
                SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
                      label: const Text('Share PDF Invoice',
                          style: TextStyle(color: Colors.white, fontSize: 15)),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red[700],
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10))),
                      onPressed: () => _sharePdf(ctx),
                    )),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.print, color: Colors.white, size: 18),
                      label: const Text('Thermal (80mm)',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue[700],
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10))),
                      onPressed: _printThermal,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.description, color: Colors.white, size: 18),
                      label: const Text('Invoice (A4)',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue[800],
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10))),
                      onPressed: _printA4,
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10))),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Done / Next Customer',
                          style: TextStyle(
                              color: kGreen,
                              fontSize: 15,
                              fontWeight: FontWeight.bold)),
                    )),
              ]),
            ),
          ),
        ),
      );
}

// ═══════════════════════════════════════════════════════════════
// SALE RETURN SCREEN
// ═══════════════════════════════════════════════════════════════
class SaleReturnScreen extends StatefulWidget {
  const SaleReturnScreen({super.key});
  @override
  State<SaleReturnScreen> createState() => _SaleReturnScreenState();
}

class _SaleReturnScreenState extends State<SaleReturnScreen> {
  final _idCtrl = TextEditingController();
  bool _searching = false, _processing = false;
  Sale? _sale;
  Map<int, double> _returnQty = {};
  List<Warehouse> _warehouses = [];
  int _selectedWarehouseId = 1;

  @override
  void initState() {
    super.initState();
    _fetchWarehouses();
  }

  Future<void> _fetchWarehouses() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/warehouses'));
      if (res.statusCode == 200) {
        setState(() {
          _warehouses = (json.decode(res.body)['data'] as List)
              .map((j) => Warehouse.fromJson(j))
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _search() async {
    final id = _idCtrl.text.trim();
    if (id.isEmpty) return;
    setState(() {
      _searching = true;
      _sale = null;
      _returnQty = {};
    });
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/sales/$id'));
      if (!mounted) return;
      if (res.statusCode == 200) {
        final s = Sale.fromJson(
            json.decode(res.body)['data'] ?? json.decode(res.body));
        setState(() {
          _sale = s;
          for (final i in s.items.where((x) => x.qty > 0)) {
            _returnQty[i.productId] = 0;
          }
        });
      } else {
        showSnack(context, 'Sale #$id not found.', color: Colors.red);
      }
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Connection error.', color: Colors.red);
      }
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  int effectivePrice(SaleItem item) =>
      (item.unitPrice * (_sale?.discountRatio ?? 1.0)).round();

  int get _refundPreview => _sale == null
      ? 0
      : _sale!.items.fold(
          0,
          (s, i) =>
              s + (effectivePrice(i) * (_returnQty[i.productId] ?? 0)).round());

  Future<void> _process() async {
    if (_sale == null) return;
    final items =
        _sale!.items.where((i) => (_returnQty[i.productId] ?? 0) > 0).toList();
    if (items.isEmpty) {
      showSnack(context, 'Select at least one item to return.',
          color: Colors.red);
      return;
    }
    setState(() => _processing = true);
    try {
      final payload = {
        'original_sale_id': _sale!.id,
        'return_items': items
            .map((i) => {
                  'product_id': i.productId,
                  'product_desc': i.productDesc,
                  'unit_price': i.unitPrice,
                  'cost_price': i.costPrice,
                  'qty': _returnQty[i.productId],
                  'effective_price': effectivePrice(i),
                })
            .toList(),
        'created_by': AppSession.userId,
        'warehouse_id': _selectedWarehouseId,
      };
      final res = await http.post(Uri.parse('$kApiUrl/api/sales/return'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode(payload));
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(children: [
              Icon(Icons.info_outline, color: Colors.orange, size: 28),
              SizedBox(width: 8),
              Text('Return Request Submitted'),
            ]),
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                      'Your return request has been submitted for approval.',
                      style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 12),
                  Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: Colors.grey[100],
                          borderRadius: BorderRadius.circular(8)),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Refund Amount: PKR ${data['refund_total']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 16)),
                            Text('Request ID: ${data['pending_id']}',
                                style: TextStyle(
                                    color: Colors.grey[600], fontSize: 12)),
                          ])),
                  const SizedBox(height: 12),
                  Text('⏳ Once approved, inventory will be restocked.',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                ]),
            actions: [
              TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    setState(() {
                      _sale = null;
                      _idCtrl.clear();
                      _returnQty = {};
                    });
                  },
                  child: const Text('OK'))
            ],
          ),
        );
      } else {
        String errorMsg = 'Failed to submit return request.';
        try {
          errorMsg = json.decode(res.body)['detail'] ?? errorMsg;
        } catch (_) {}
        showSnack(context, errorMsg, color: Colors.red);
      }
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Error: $e', color: Colors.red);
      }
    } finally {
      if (mounted) {
        setState(() => _processing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sale Return')),
        body: Column(children: [
          Container(
              color: Colors.white,
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Expanded(
                    child: TextField(
                        controller: _idCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            kField('Enter Sale ID', icon: Icons.receipt_long),
                        onSubmitted: (_) => _search())),
                const SizedBox(width: 10),
                ElevatedButton(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: kGreen,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12))),
                    onPressed: _searching ? null : _search,
                    child: _searching
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 2))
                        : const Text('Search',
                            style: TextStyle(color: Colors.white))),
              ])),
          Expanded(
              child: _sale == null
                  ? Center(
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                          Icon(Icons.assignment_return,
                              size: 80, color: Colors.grey[300]),
                          const SizedBox(height: 12),
                          Text('Enter a Sale ID to process a return.',
                              style: TextStyle(color: Colors.grey[500])),
                        ]))
                  : ListView(padding: const EdgeInsets.all(14), children: [
                      Card(
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text('Sale #${_sale!.id}',
                                              style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold)),
                                          Text('PKR ${_sale!.finalTotal}',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 16,
                                                  color: kGreen)),
                                        ]),
                                    Text(_sale!.date,
                                        style:
                                            TextStyle(color: Colors.grey[600])),
                                    const Divider(),
                                    Row(
                                      children: [
                                        const Text('Return to Warehouse: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                        const SizedBox(width: 8),
                                        DropdownButton<int>(
                                          value: _selectedWarehouseId,
                                          style: const TextStyle(color: Colors.indigo, fontSize: 13, fontWeight: FontWeight.bold),
                                          underline: const SizedBox(),
                                          items: _warehouses
                                              .map((w) => DropdownMenuItem(
                                                    value: w.id,
                                                    child: Text(w.name),
                                                  ))
                                              .toList(),
                                          onChanged: (v) {
                                            if (v != null) {
                                              setState(() => _selectedWarehouseId = v);
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                    if (_sale!.discountAmount > 0) ...[
                                      const SizedBox(height: 6),
                                      Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                              color: Colors.orange[50],
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                          child: Text(
                                              '⚠️ Discount PKR ${_sale!.discountAmount} — refund at paid price.',
                                              style: TextStyle(
                                                  color: Colors.orange[800],
                                                  fontSize: 12))),
                                    ],
                                  ]))),
                      const SizedBox(height: 8),
                      ..._sale!.items.where((i) => i.qty > 0).map((item) {
                        final rQty = _returnQty[item.productId] ?? 0;
                        final ep = effectivePrice(item);
                        return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                            child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                child: Row(children: [
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(item.productDesc,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold)),
                                        Text(
                                            'Sold: ${item.qty}x  |  PKR ${item.unitPrice}',
                                            style: TextStyle(
                                                color: Colors.grey[600],
                                                fontSize: 12)),
                                        if (_sale!.discountAmount > 0)
                                          Text('Refund: PKR $ep/unit',
                                              style: TextStyle(
                                                  color: Colors.orange[700],
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600)),
                                      ])),
                                  Row(children: [
                                    IconButton(
                                        icon: const Icon(
                                            Icons.remove_circle_outline,
                                            color: Colors.orange),
                                        onPressed: rQty > 0
                                            ? () => setState(() =>
                                                _returnQty[item.productId] =
                                                    (rQty - 1).clamp(0, 999))
                                            : null),
                                    Container(
                                        width: 32,
                                        alignment: Alignment.center,
                                        child: Text(
                                            rQty.toStringAsFixed(0),
                                            style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                                color: rQty > 0
                                                    ? Colors.red[700]
                                                    : Colors.black))),
                                    IconButton(
                                        icon: const Icon(
                                            Icons.add_circle_outline,
                                            color: Colors.green),
                                        onPressed: rQty < item.qty
                                            ? () => setState(() =>
                                                _returnQty[item.productId] =
                                                    rQty + 1)
                                            : null),
                                  ]),
                                ])));
                      }),
                    ])),
          if (_sale != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, -3))
              ]),
              child: SafeArea(
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Refund Amount',
                              style:
                                  TextStyle(color: Colors.grey, fontSize: 13)),
                          Text('PKR $_refundPreview',
                              style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: _refundPreview > 0
                                      ? Colors.red[700]
                                      : Colors.black)),
                        ]),
                    ElevatedButton.icon(
                        icon: const Icon(Icons.assignment_return,
                            color: Colors.white),
                        label: const Text('Submit Return',
                            style:
                                TextStyle(color: Colors.white, fontSize: 15)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red[700],
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 16),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12))),
                        onPressed: _processing ? null : _process),
                  ])),
            ),
        ]),
      );
}
