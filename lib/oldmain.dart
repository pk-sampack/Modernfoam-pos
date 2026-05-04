import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  runApp(const ModernFoamPOS());
}

// ═════════════════════════════════════════════════════════════════
// DATA MODELS
// ═════════════════════════════════════════════════════════════════

/// public.inventory
class Product {
  final int    id;
  final String name;
  final String size;
  final String thickness;
  final String itemType;
  final String category;
  final int    price;
  final int    costPrice;
  final int    quantity;
  final int    stockQty;

  Product({
    required this.id,       required this.name,
    required this.size,     required this.thickness,
    required this.itemType, required this.category,
    required this.price,    required this.costPrice,
    required this.quantity, required this.stockQty,
  });

  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id:        j['id']         ?? 0,
    name:      j['name']       ?? 'Unknown',
    size:      j['size']       ?? '',
    thickness: j['thickness']  ?? '',
    itemType:  j['item_type']  ?? '',
    category:  j['category']   ?? '',
    price:     j['price']      ?? 0,
    costPrice: j['cost_price'] ?? 0,
    quantity:  j['quantity']   ?? 0,
    stockQty:  j['stock_qty']  ?? 0,
  );
}

/// public.sales_items
class SaleItem {
  final int    id;
  final int    saleId;
  final int    productId;
  final String productDesc;
  final int    qty;
  final int    unitPrice;
  final int    costPrice;
  final int    subtotal;

  SaleItem({
    required this.id,          required this.saleId,
    required this.productId,   required this.productDesc,
    required this.qty,         required this.unitPrice,
    required this.costPrice,   required this.subtotal,
  });

  int get profit => (unitPrice - costPrice) * qty;

  factory SaleItem.fromJson(Map<String, dynamic> j) => SaleItem(
    id:          j['id']           ?? 0,
    saleId:      j['sale_id']      ?? 0,
    productId:   j['product_id']   ?? 0,
    productDesc: j['product_desc'] ?? j['item_desc'] ?? '',
    qty:         j['qty']          ?? 0,
    unitPrice:   j['unit_price']   ?? j['price'] ?? 0,
    costPrice:   j['cost_price']   ?? 0,
    subtotal:    j['subtotal']     ?? 0,
  );
}

/// public.sales
class Sale {
  final int            id;
  final String         date;
  final String         customerPhone;
  final int            totalAmount;
  final int            discountAmount;
  final int            carriageCharge;
  final int            finalTotal;
  final String         status;
  final List<SaleItem> items;

  Sale({
    required this.id,             required this.date,
    required this.customerPhone,  required this.totalAmount,
    required this.discountAmount, required this.carriageCharge,
    required this.finalTotal,     required this.status,
    required this.items,
  });

  int get profit => items.fold(0, (s, i) => s + i.profit);

  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
    id:             j['id']               ?? 0,
    date:           j['date']             ?? '',
    customerPhone:  j['customer_phone']   ?? '',
    totalAmount:    j['total_amount']     ?? 0,
    discountAmount: j['discount_amount']  ?? 0,
    carriageCharge: j['carriage_charge']  ?? 0,
    finalTotal:     j['final_total']      ?? 0,
    status:         j['status']           ?? 'Completed',
    items: (j['items'] as List<dynamic>? ?? [])
        .map((i) => SaleItem.fromJson(i))
        .toList(),
  );
}

// ═════════════════════════════════════════
// APP ROOT
// ═════════════════════════════════════════
class ModernFoamPOS extends StatelessWidget {
  const ModernFoamPOS({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title:                     'Modern Foam POS',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      primaryColor: Colors.green[800],
      colorScheme:  ColorScheme.fromSeed(seedColor: Colors.green),
      useMaterial3: true,
    ),
    home: const MainDashboard(),
  );
}

// ═════════════════════════════════════════
// MAIN DASHBOARD
// ═════════════════════════════════════════
class MainDashboard extends StatefulWidget {
  const MainDashboard({super.key});
  @override
  State<MainDashboard> createState() => _MainDashboardState();
}

class _MainDashboardState extends State<MainDashboard> {
  int _selectedIndex = 0;
  late final List<Widget> _screens = [
    const POSScreen(),
    const Center(child: Text('📦 Inventory Screen', style: TextStyle(fontSize: 20))),
    const SaleReturnScreen(),
    const SaleReportsScreen(),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    appBar: AppBar(
      title: const Text('Modern Foam Center',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      backgroundColor: Colors.green[800],
    ),
    body: _screens[_selectedIndex],
    bottomNavigationBar: BottomNavigationBar(
      currentIndex:        _selectedIndex,
      selectedItemColor:   Colors.green[800],
      unselectedItemColor: Colors.grey,
      onTap: (i) => setState(() => _selectedIndex = i),
      type: BottomNavigationBarType.fixed,
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.shopping_cart),     label: 'POS'),
        BottomNavigationBarItem(icon: Icon(Icons.inventory_2),       label: 'Inventory'),
        BottomNavigationBarItem(icon: Icon(Icons.assignment_return), label: 'Returns'),
        BottomNavigationBarItem(icon: Icon(Icons.bar_chart),         label: 'Reports'),
      ],
    ),
  );
}

// ═════════════════════════════════════════
// POS SCREEN
// ═════════════════════════════════════════
class POSScreen extends StatefulWidget {
  const POSScreen({super.key});
  @override
  State<POSScreen> createState() => _POSScreenState();
}

class _POSScreenState extends State<POSScreen> {
  final String apiUrl = 'http://13.62.45.123:8000';

  String _selectedCategory = 'All';
  String _searchQuery      = '';
  bool   _isLoading        = true;

  List<Product>              _inventory = [];
  final List<Map<String, dynamic>> _cart      = [];

  @override
  void initState() { super.initState(); _fetchInventory(); }

  Future<void> _fetchInventory() async {
    try {
      final res = await http.get(Uri.parse('$apiUrl/api/inventory'));
      if (res.statusCode == 200) {
        final items = (json.decode(res.body)['data'] as List<dynamic>);
        setState(() {
          _inventory = items.map((j) => Product.fromJson(j)).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Inventory error: $e');
      setState(() => _isLoading = false);
      if (mounted) _snack('Could not connect to API.', Colors.red);
    }
  }

  // ── Opens the checkout dialog before sending to backend ──────────
  void _openCheckoutDialog() {
    if (_cart.isEmpty) return;
    showModalBottomSheet(
      context:       context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CheckoutSheet(
        cart:    _cart,
        apiUrl:  apiUrl,
        onSuccess: (saleId, purchasedItems, finalTotal,
                    discountAmount, carriageCharge) {
          setState(() => _cart.clear());
          _fetchInventory();
          Navigator.push(context, MaterialPageRoute(
            builder: (_) => ReceiptScreen(
              saleId:         saleId,
              cartItems:      purchasedItems,
              grandTotal:     finalTotal,
              discountAmount: discountAmount,
              carriageCharge: carriageCharge,
            ),
          ));
        },
      ),
    );
  }

  // ── Helpers ───────────────────────────────
  List<Product> get _filtered => _inventory.where((p) {
    final matchCat    = _selectedCategory == 'All' || p.itemType == _selectedCategory;
    final q           = _searchQuery.toLowerCase();
    final matchSearch = p.name.toLowerCase().contains(q) ||
                        p.size.toLowerCase().contains(q) ||
                        p.thickness.toLowerCase().contains(q);
    return matchCat && matchSearch;
  }).toList();

  List<String> get _categories {
    final types = _inventory.map((p) => p.itemType).toSet().toList()
      ..removeWhere((c) => c.isEmpty);
    return ['All', ...types];
  }

  IconData _catIcon(String cat) {
    final c = cat.toLowerCase();
    if (c.contains('mattress'))  return Icons.bed;
    if (c.contains('furniture')) return Icons.chair;
    if (c.contains('foam'))      return Icons.layers;
    if (c.contains('pillow'))    return Icons.airline_seat_flat;
    return Icons.apps;
  }

  void _addToCart(Product p) {
    setState(() {
      final idx = _cart.indexWhere((i) => (i['product'] as Product).id == p.id);
      if (idx != -1) {
        if (_cart[idx]['qty'] < p.quantity) {
          _cart[idx]['qty']++;
          _snack('Added another ${p.name}!', Colors.green[700]!);
        } else {
          _snack('Not enough stock!', Colors.red);
        }
      } else if (p.quantity > 0) {
        _cart.add({'product': p, 'qty': 1});
        _snack('${p.name} added!', Colors.green[700]!);
      }
    });
  }

  void _snack(String msg, Color color) =>
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg),
            duration: const Duration(milliseconds: 700), backgroundColor: color));

  int get _cartTotal => _cart.fold(
    0, (s, i) => s + (i['product'] as Product).price * (i['qty'] as int));

  void _showCartSheet() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Container(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Current Bill Items',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const Divider(),
              Expanded(
                child: _cart.isEmpty
                    ? const Center(child: Text('Cart is empty'))
                    : ListView.builder(
                        itemCount: _cart.length,
                        itemBuilder: (_, i) {
                          final prod = _cart[i]['product'] as Product;
                          final qty  = _cart[i]['qty'] as int;
                          return ListTile(
                            leading: const Icon(Icons.check_circle, color: Colors.green),
                            title:    Text('${prod.name} ${prod.size}'),
                            subtitle: Text('PKR ${prod.price * qty}'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline, color: Colors.orange),
                                  onPressed: () {
                                    setModal(() {
                                      if (_cart[i]['qty'] > 1) {
                                        _cart[i]['qty']--;
                                      } else {
                                        _cart.removeAt(i);
                                      }
                                    });
                                    setState(() {});
                                  },
                                ),
                                Text('$qty', style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.bold)),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline, color: Colors.green),
                                  onPressed: () {
                                    if (_cart[i]['qty'] < prod.quantity) {
                                      setModal(() => _cart[i]['qty']++);
                                      setState(() {});
                                    } else {
                                      ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                                        content: Text('Max stock reached!'),
                                        backgroundColor: Colors.red,
                                      ));
                                    }
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete, color: Colors.red),
                                  onPressed: () {
                                    setModal(() => _cart.removeAt(i));
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red[100]),
                  onPressed: () { setState(() => _cart.clear()); Navigator.pop(ctx); },
                  child: const Text('Clear Bill', style: TextStyle(color: Colors.red)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    final list = _filtered;

    return Column(
      children: [
        // Search
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: TextField(
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              hintText:  '🔍 Search name, size, thickness...',
              border:    OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              filled:    true, fillColor: Colors.grey[200],
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            ),
          ),
        ),

        // Category chips
        SizedBox(
          height: 90,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding:     const EdgeInsets.symmetric(horizontal: 12),
            itemCount:   _categories.length,
            itemBuilder: (_, i) {
              final cat  = _categories[i];
              final isSel = _selectedCategory == cat;
              return GestureDetector(
                onTap: () => setState(() => _selectedCategory = cat),
                child: Container(
                  width: 90, margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color:        isSel ? Colors.green[800] : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border:       Border.all(color: isSel ? Colors.transparent : Colors.grey[300]!),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 5, offset: const Offset(0, 2))],
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(_catIcon(cat), color: isSel ? Colors.white : Colors.green[800], size: 28),
                    const SizedBox(height: 6),
                    Text(cat,
                        style: TextStyle(color: isSel ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.bold, fontSize: 12),
                        textAlign: TextAlign.center, maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  ]),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),

        // Product grid
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('No items found.', style: TextStyle(color: Colors.grey)))
              : GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220, childAspectRatio: 1.05,
                    crossAxisSpacing:   12,  mainAxisSpacing:  12,
                  ),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final p   = list[i];
                    final oos = p.quantity <= 0;
                    return IgnorePointer(
                      ignoring: oos,
                      child: Opacity(
                        opacity: oos ? 0.5 : 1.0,
                        child: InkWell(
                          onTap: () => _addToCart(p),
                          child: Card(
                            elevation: 2, color: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Text(p.name,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                    textAlign: TextAlign.center, maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                                const SizedBox(height: 2),
                                Text(
                                  [p.size, p.thickness].where((s) => s.isNotEmpty).join(' · '),
                                  style: TextStyle(color: Colors.grey[600], fontSize: 11),
                                  textAlign: TextAlign.center,
                                ),
                                if (oos) ...[
                                  const SizedBox(height: 4),
                                  const Text('Out of Stock', style: TextStyle(
                                      color: Colors.red, fontWeight: FontWeight.bold, fontSize: 11)),
                                ] else ...[
                                  const SizedBox(height: 2),
                                  Text('Stock: ${p.quantity}',
                                      style: TextStyle(color: Colors.grey[500], fontSize: 10)),
                                ],
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(color: Colors.green[50],
                                      borderRadius: BorderRadius.circular(8)),
                                  child: Text('PKR ${p.price}',
                                      style: TextStyle(color: Colors.green[800],
                                          fontWeight: FontWeight.bold)),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),

        // Checkout bar
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10, offset: const Offset(0, -5))],
          ),
          child: SafeArea(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                GestureDetector(
                  onTap: _showCartSheet,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${_cart.length} Items (Tap to edit) 👆',
                        style: TextStyle(fontSize: 14, color: Colors.blue[700],
                            fontWeight: FontWeight.bold)),
                    Text('PKR $_cartTotal',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold,
                            color: Colors.green[800])),
                  ]),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green[800],
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _cart.isEmpty ? null : _openCheckoutDialog,
                  child: const Text('Checkout',
                      style: TextStyle(fontSize: 18, color: Colors.white)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════
// CHECKOUT SHEET  (discount + carriage)
// ═════════════════════════════════════════
class CheckoutSheet extends StatefulWidget {
  final List<Map<String, dynamic>> cart;
  final String                     apiUrl;
  final Function(int saleId, List<Map<String, dynamic>> items,
      int finalTotal, int discountAmount, int carriageCharge) onSuccess;

  const CheckoutSheet({
    super.key,
    required this.cart,
    required this.apiUrl,
    required this.onSuccess,
  });

  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  // Discount
  String _discountType  = 'flat';          // 'flat' | 'percentage'
  final  _discountCtrl  = TextEditingController(text: '0');

  // Carriage
  final  _carriageCtrl  = TextEditingController(text: '0');

  bool _isProcessing = false;

  // ── Live calculations ─────────────────────
  int get _subtotal => widget.cart.fold(
    0, (s, i) => s + (i['product'] as Product).price * (i['qty'] as int));

  int get _discountAmount {
    final val = double.tryParse(_discountCtrl.text) ?? 0;
    if (_discountType == 'percentage') {
      return ((_subtotal * val) / 100).round().clamp(0, _subtotal);
    }
    return val.toInt().clamp(0, _subtotal);
  }

  int get _carriageAmount => int.tryParse(_carriageCtrl.text) ?? 0;

  int get _finalTotal => _subtotal - _discountAmount + _carriageAmount;

  // ── Send to backend ───────────────────────
  Future<void> _confirm() async {
    setState(() => _isProcessing = true);
    try {
      final discountVal = double.tryParse(_discountCtrl.text) ?? 0;

      final payload = {
        'customer_phone':  '',
        'discount_type':   _discountType,       // 'flat' | 'percentage'
        'discount_value':  discountVal,          // raw input value
        'carriage_charge': _carriageAmount,
        'cart_items': widget.cart.map((c) {
          final prod = c['product'] as Product;
          final qty  = c['qty'] as int;
          return {
            'product_id':   prod.id,
            'product_desc': '${prod.name} ${prod.size}',
            'unit_price':   prod.price,
            'cost_price':   prod.costPrice,
            'qty':          qty,
            'subtotal':     prod.price * qty,
          };
        }).toList(),
      };

      final res = await http.post(
        Uri.parse('${widget.apiUrl}/api/checkout'),
        headers: {'Content-Type': 'application/json'},
        body:    json.encode(payload),
      );

      if (res.statusCode == 200) {
        final data        = json.decode(res.body);
        final saleId      = data['sale_id'] as int;
        final finalTotal  = data['final_total']     as int;
        final discountAmt = data['discount_amount'] as int;
        final carriage    = data['carriage_charge'] as int;

        final purchasedItems = List<Map<String, dynamic>>.from(widget.cart);

        if (mounted) {
          Navigator.pop(context);   // close sheet
          widget.onSuccess(saleId, purchasedItems, finalTotal, discountAmt, carriage);
        }
      } else {
        throw Exception('Server error: ${res.body}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Checkout failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 20, right: 20, top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Center(
              child: Container(width: 40, height: 4,
                  decoration: BoxDecoration(color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 16),

            const Text('Finalise Bill',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),

            // ── Item summary ───────────────────────
            ...widget.cart.map((c) {
              final prod = c['product'] as Product;
              final qty  = c['qty'] as int;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Expanded(child: Text('${prod.name} ${prod.size}',
                      style: const TextStyle(fontSize: 13))),
                  Text('${qty}x PKR ${prod.price}',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                  const SizedBox(width: 8),
                  Text('PKR ${prod.price * qty}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                ]),
              );
            }),

            const Divider(height: 24),

            // ── Discount section ───────────────────
            const Text('Discount', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 10),

            // Toggle: Flat / Percentage
            Row(children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _discountType = 'flat'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: _discountType == 'flat' ? Colors.green[800] : Colors.grey[100],
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: Center(
                      child: Text('Flat (PKR)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _discountType == 'flat' ? Colors.white : Colors.black87)),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _discountType = 'percentage'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: _discountType == 'percentage' ? Colors.green[800] : Colors.grey[100],
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(10)),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: Center(
                      child: Text('Percentage (%)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _discountType == 'percentage'
                                  ? Colors.white
                                  : Colors.black87)),
                    ),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 10),

            // Discount value input
            TextField(
              controller:   _discountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
              onChanged:    (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: _discountType == 'flat'
                    ? 'Enter discount amount in PKR'
                    : 'Enter discount percentage (e.g. 10)',
                prefixIcon: Icon(
                    _discountType == 'flat' ? Icons.money : Icons.percent,
                    color: Colors.green[800]),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                suffixText: _discountType == 'flat' ? 'PKR' : '%',
              ),
            ),

            const SizedBox(height: 16),

            // ── Carriage section ───────────────────
            const Text('Carriage / Delivery Charge',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 10),
            TextField(
              controller:   _carriageCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged:    (_) => setState(() {}),
              decoration: InputDecoration(
                hintText:   'Enter carriage charge (0 if none)',
                prefixIcon: Icon(Icons.local_shipping, color: Colors.green[800]),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                suffixText: 'PKR',
              ),
            ),

            const SizedBox(height: 20),

            // ── Bill breakdown ─────────────────────
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color:        Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
                border:       Border.all(color: Colors.grey[200]!),
              ),
              child: Column(children: [
                _billRow('Subtotal', 'PKR $_subtotal', Colors.black87),
                if (_discountAmount > 0)
                  _billRow(
                    _discountType == 'percentage'
                        ? 'Discount (${_discountCtrl.text}%)'
                        : 'Discount',
                    '- PKR $_discountAmount',
                    Colors.orange[700]!,
                  ),
                if (_carriageAmount > 0)
                  _billRow('Carriage', '+ PKR $_carriageAmount', Colors.blue[700]!),
                const Divider(height: 16),
                _billRow('FINAL TOTAL', 'PKR $_finalTotal', Colors.green[800]!,
                    bold: true, fontSize: 18),
              ]),
            ),

            const SizedBox(height: 20),

            // ── Confirm button ─────────────────────
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green[800],
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _isProcessing ? null : _confirm,
                child: _isProcessing
                    ? const SizedBox(width: 24, height: 24,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                    : Text('Confirm & Checkout — PKR $_finalTotal',
                        style: const TextStyle(fontSize: 17, color: Colors.white,
                            fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _billRow(String label, String value, Color valueColor,
      {bool bold = false, double fontSize = 14}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontSize: fontSize,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
            Text(value, style: TextStyle(fontSize: fontSize, color: valueColor,
                fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
          ],
        ),
      );
}

// ═════════════════════════════════════════
// RECEIPT SCREEN
// ═════════════════════════════════════════
class ReceiptScreen extends StatelessWidget {
  final int                        saleId;
  final List<Map<String, dynamic>> cartItems;
  final int                        grandTotal;
  final int                        discountAmount;
  final int                        carriageCharge;

  const ReceiptScreen({
    super.key,
    required this.saleId,
    required this.cartItems,
    required this.grandTotal,
    required this.discountAmount,
    required this.carriageCharge,
  });

  int get _subtotal => cartItems.fold(
    0, (s, i) => s + (i['product'] as Product).price * (i['qty'] as int));

  String get _dateString {
    final d = DateTime.now();
    return '${d.day}/${d.month}/${d.year}  ${d.hour}:${d.minute.toString().padLeft(2,'0')}';
  }

  Future<void> _shareOnWhatsApp(BuildContext context) async {
    final buf = StringBuffer()
      ..writeln('🛒 *MODERN FOAM CENTER*')
      ..writeln('📅 $_dateString')
      ..writeln('🧾 Receipt #: $saleId')
      ..writeln('─────────────────────');
    for (final item in cartItems) {
      final prod = item['product'] as Product;
      final qty  = item['qty'] as int;
      buf..writeln('${prod.name} ${prod.size}')
         ..writeln('  ${qty}x PKR ${prod.price}  =  PKR ${prod.price * qty}');
    }
    buf.writeln('─────────────────────');
    if (discountAmount > 0) buf.writeln('🏷 Discount:  - PKR $discountAmount');
    if (carriageCharge > 0) buf.writeln('🚚 Carriage:  + PKR $carriageCharge');
    buf..writeln('💰 *TOTAL: PKR $grandTotal*')
       ..writeln('Thank you for shopping with us! 🙏');

    final encoded = Uri.encodeComponent(buf.toString());
    final appUri  = Uri.parse('whatsapp://send?text=$encoded');
    final webUri  = Uri.parse('https://wa.me/?text=$encoded');
    if (await canLaunchUrl(appUri)) {
      await launchUrl(appUri);
    } else if (await canLaunchUrl(webUri)) {
      await launchUrl(webUri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('WhatsApp not installed.'), backgroundColor: Colors.red));
    }
  }

  Future<void> _printReceipt() async {
    final doc = pw.Document();
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80,
      margin:     const pw.EdgeInsets.all(12),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Center(child: pw.Text('MODERN FOAM CENTER',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 4),
          pw.Center(child: pw.Text(_dateString, style: const pw.TextStyle(fontSize: 10))),
          pw.Center(child: pw.Text('Receipt #: $saleId', style: const pw.TextStyle(fontSize: 10))),
          pw.Divider(thickness: 1),
          ...cartItems.map((item) {
            final prod = item['product'] as Product;
            final qty  = item['qty'] as int;
            return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(child: pw.Text('${qty}x  ${prod.name} ${prod.size}',
                      style: const pw.TextStyle(fontSize: 11))),
                  pw.Text('PKR ${prod.price * qty}',
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            );
          }),
          pw.Divider(thickness: 1),
          if (discountAmount > 0)
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Text('Discount', style: const pw.TextStyle(fontSize: 11)),
              pw.Text('- PKR $discountAmount',
                  style: const pw.TextStyle(fontSize: 11)),
            ]),
          if (carriageCharge > 0)
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Text('Carriage', style: const pw.TextStyle(fontSize: 11)),
              pw.Text('+ PKR $carriageCharge',
                  style: const pw.TextStyle(fontSize: 11)),
            ]),
          pw.Divider(thickness: 1),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('GRAND TOTAL',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.Text('PKR $grandTotal',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          ]),
          pw.SizedBox(height: 12),
          pw.Center(child: pw.Text('Thank you for your purchase!',
              style: const pw.TextStyle(fontSize: 10))),
        ],
      ),
    ));
    await Printing.layoutPdf(onLayout: (_) async => doc.save(), name: 'Receipt_$saleId');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.grey[200],
    appBar: AppBar(
      title:                    const Text('Transaction Complete', style: TextStyle(color: Colors.white)),
      backgroundColor:          Colors.green[800],
      automaticallyImplyLeading: false,
    ),
    body: SingleChildScrollView(
      child: Center(
        child: Container(
          width: 350, margin: const EdgeInsets.all(20), padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(8),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 10, offset: const Offset(0, 5))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 60),
            const SizedBox(height: 12),
            const Text('MODERN FOAM CENTER',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 1.5)),
            const SizedBox(height: 4),
            Text(_dateString, style: TextStyle(color: Colors.grey[600], fontSize: 14)),
            const SizedBox(height: 4),
            Text('Receipt #: $saleId', style: const TextStyle(fontWeight: FontWeight.bold)),
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Divider(thickness: 2)),

            // Items
            ListView.builder(
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              itemCount: cartItems.length,
              itemBuilder: (_, i) {
                final prod = cartItems[i]['product'] as Product;
                final qty  = cartItems[i]['qty'] as int;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${qty}x ', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Expanded(child: Text('${prod.name} ${prod.size}')),
                    Text('PKR ${prod.price * qty}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ]),
                );
              },
            ),

            const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),

            // Totals breakdown
            _receiptRow('Subtotal', 'PKR $_subtotal', Colors.black87),
            if (discountAmount > 0)
              _receiptRow('Discount', '- PKR $discountAmount', Colors.orange[700]!),
            if (carriageCharge > 0)
              _receiptRow('Carriage', '+ PKR $carriageCharge', Colors.blue[700]!),
            const Divider(height: 16),
            _receiptRow('GRAND TOTAL', 'PKR $grandTotal', Colors.green[800]!,
                bold: true, fontSize: 18),

            const SizedBox(height: 28),

            // WhatsApp
            SizedBox(width: double.infinity,
              child: ElevatedButton.icon(
                icon:  const Icon(Icons.send, color: Colors.white),
                label: const Text('Send via WhatsApp',
                    style: TextStyle(color: Colors.white, fontSize: 16)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => _shareOnWhatsApp(context),
              ),
            ),
            const SizedBox(height: 12),

            // Print
            SizedBox(width: double.infinity,
              child: ElevatedButton.icon(
                icon:  const Icon(Icons.print, color: Colors.white),
                label: const Text('Print Hard Copy',
                    style: TextStyle(color: Colors.white, fontSize: 16)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue[700],
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _printReceipt,
              ),
            ),
            const SizedBox(height: 12),

            // Done
            SizedBox(width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => Navigator.pop(context),
                child: Text('Done / Next Customer',
                    style: TextStyle(color: Colors.green[800], fontSize: 16,
                        fontWeight: FontWeight.bold)),
              ),
            ),
          ]),
        ),
      ),
    ),
  );

  Widget _receiptRow(String label, String value, Color valueColor,
      {bool bold = false, double fontSize = 14}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(label, style: TextStyle(fontSize: fontSize,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          Text(value, style: TextStyle(fontSize: fontSize, color: valueColor,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
        ]),
      );
}

// ═════════════════════════════════════════
// SALE RETURN SCREEN
// ═════════════════════════════════════════
class SaleReturnScreen extends StatefulWidget {
  const SaleReturnScreen({super.key});
  @override
  State<SaleReturnScreen> createState() => _SaleReturnScreenState();
}

class _SaleReturnScreenState extends State<SaleReturnScreen> {
  final String apiUrl = 'http://13.62.45.123:8000';
  final _idCtrl = TextEditingController();

  bool  _isSearching  = false;
  bool  _isProcessing = false;
  Sale? _foundSale;
  Map<int, int> _returnQty = {};

  Future<void> _searchSale() async {
    final id = _idCtrl.text.trim();
    if (id.isEmpty) return;
    setState(() { _isSearching = true; _foundSale = null; _returnQty = {}; });
    try {
      final res = await http.get(Uri.parse('$apiUrl/api/sales/$id'));
      if (res.statusCode == 200) {
        final sale = Sale.fromJson(json.decode(res.body)['data'] ?? json.decode(res.body));
        setState(() {
          _foundSale = sale;
          for (final item in sale.items) {
            _returnQty[item.productId] = 0;
          }
        });
      } else {
        _err('Sale #$id not found.');
      }
    } catch (_) { _err('Could not connect to server.'); }
    finally { setState(() => _isSearching = false); }
  }

  Future<void> _processReturn() async {
    if (_foundSale == null) return;
    final items = _foundSale!.items
        .where((i) => (_returnQty[i.productId] ?? 0) > 0).toList();
    if (items.isEmpty) { _err('Select at least one item to return.'); return; }

    setState(() => _isProcessing = true);
    try {
      final payload = {
        'original_sale_id': _foundSale!.id,
        'return_items': items.map((i) {
          final rQty = _returnQty[i.productId] ?? 0;
          return {
            'product_id':   i.productId,
            'product_desc': i.productDesc,
            'unit_price':   i.unitPrice,
            'cost_price':   i.costPrice,
            'qty':          rQty,
            'subtotal':     i.unitPrice * rQty,
          };
        }).toList(),
      };
      final res = await http.post(Uri.parse('$apiUrl/api/sales/return'),
          headers: {'Content-Type': 'application/json'}, body: json.encode(payload));
      if (res.statusCode == 200) {
        final refund = items.fold(0,
            (s, i) => s + i.unitPrice * (_returnQty[i.productId] ?? 0));
        if (mounted) _showSuccess(refund, items);
      } else {
        _err('Return failed. Server error.');
      }
    } catch (_) { _err('Could not connect to server.'); }
    finally { setState(() => _isProcessing = false); }
  }

  void _showSuccess(int refund, List<SaleItem> items) {
    showDialog(context: context, builder: (_) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(children: [
        Icon(Icons.check_circle, color: Colors.green, size: 28),
        SizedBox(width: 8), Text('Return Successful'),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sale #${_foundSale!.id} — return processed.'),
          const SizedBox(height: 12),
          ...items.map((i) {
            final rQty = _returnQty[i.productId] ?? 0;
            return Padding(padding: const EdgeInsets.only(bottom: 4),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Expanded(child: Text(i.productDesc, style: const TextStyle(fontSize: 13))),
                Text('${rQty}x  PKR ${i.unitPrice * rQty}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              ]));
          }),
          const Divider(),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Refund Amount', style: TextStyle(fontWeight: FontWeight.bold)),
            Text('PKR $refund',
                style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red[700], fontSize: 16)),
          ]),
          const SizedBox(height: 6),
          Text('Stock restocked automatically.',
              style: TextStyle(color: Colors.grey[600], fontSize: 12)),
        ],
      ),
      actions: [TextButton(
        onPressed: () {
          Navigator.pop(context);
          setState(() { _foundSale = null; _idCtrl.clear(); _returnQty = {}; });
        },
        child: const Text('Done'),
      )],
    ));
  }

  void _err(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red));
    }
  }

  int get _refundPreview => _foundSale == null ? 0 :
      _foundSale!.items.fold(0,
          (s, i) => s + i.unitPrice * (_returnQty[i.productId] ?? 0));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.grey[100],
    body: Column(children: [
      Container(
        color: Colors.white, padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Sale Return',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Enter Sale ID to process a return.',
              style: TextStyle(color: Colors.grey[600], fontSize: 13)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _idCtrl, keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: 'Sale ID (e.g. 42)',
                  prefixIcon: const Icon(Icons.receipt_long),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                onSubmitted: (_) => _searchSale(),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[800],
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _isSearching ? null : _searchSale,
              child: _isSearching
                  ? const SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text('Search', style: TextStyle(color: Colors.white)),
            ),
          ]),
        ]),
      ),
      Expanded(
        child: _foundSale == null
            ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.assignment_return, size: 80, color: Colors.grey[300]),
                const SizedBox(height: 16),
                Text('Search for a sale to begin a return.',
                    style: TextStyle(color: Colors.grey[500], fontSize: 16)),
              ]))
            : ListView(padding: const EdgeInsets.all(16), children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: Padding(padding: const EdgeInsets.all(16),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Sale #${_foundSale!.id}',
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        Text(_foundSale!.date,
                            style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                        if (_foundSale!.customerPhone.isNotEmpty)
                          Text(_foundSale!.customerPhone,
                              style: TextStyle(color: Colors.grey[500], fontSize: 12)),
                      ]),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('PKR ${_foundSale!.finalTotal}',
                            style: TextStyle(color: Colors.green[800],
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: Colors.green[50],
                              borderRadius: BorderRadius.circular(6)),
                          child: Text(_foundSale!.status,
                              style: TextStyle(fontSize: 11, color: Colors.green[800])),
                        ),
                      ]),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Select quantities to return:',
                    style: TextStyle(color: Colors.grey[700], fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                ..._foundSale!.items.where((i) => i.qty > 0).map((item) {
                  final rQty = _returnQty[item.productId] ?? 0;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(children: [
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.productDesc,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            Text('Sold: ${item.qty} × PKR ${item.unitPrice}  =  PKR ${item.subtotal}',
                                style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                          ],
                        )),
                        Row(children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: Colors.orange),
                            onPressed: rQty > 0
                                ? () => setState(() => _returnQty[item.productId] = rQty - 1)
                                : null,
                          ),
                          Container(width: 32, alignment: Alignment.center,
                            child: Text('$rQty', style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold,
                                color: rQty > 0 ? Colors.red[700] : Colors.black))),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline, color: Colors.green),
                            onPressed: rQty < item.qty
                                ? () => setState(() => _returnQty[item.productId] = rQty + 1)
                                : null,
                          ),
                        ]),
                      ]),
                    ),
                  );
                }),
              ]),
      ),
      if (_foundSale != null)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 10, offset: const Offset(0, -4))],
          ),
          child: SafeArea(child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Refund Amount', style: TextStyle(fontSize: 13, color: Colors.grey)),
                Text('PKR $_refundPreview', style: TextStyle(
                    fontSize: 24, fontWeight: FontWeight.bold,
                    color: _refundPreview > 0 ? Colors.red[700] : Colors.black)),
              ]),
              ElevatedButton.icon(
                icon:  const Icon(Icons.assignment_return, color: Colors.white),
                label: const Text('Process Return',
                    style: TextStyle(color: Colors.white, fontSize: 16)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red[700],
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _isProcessing ? null : _processReturn,
              ),
            ],
          )),
        ),
    ]),
  );
}

// ═════════════════════════════════════════
// SALE REPORTS SCREEN
// ═════════════════════════════════════════
class SaleReportsScreen extends StatefulWidget {
  const SaleReportsScreen({super.key});
  @override
  State<SaleReportsScreen> createState() => _SaleReportsScreenState();
}

class _SaleReportsScreenState extends State<SaleReportsScreen> {
  final String apiUrl = 'http://13.62.45.123:8000';

  String _filter = 'Today';
  final List<String> _filters = ['Today', 'This Week', 'This Month', 'Custom'];

  DateTime _from = DateTime.now();
  DateTime _to   = DateTime.now();

  bool       _isLoading = false;
  List<Sale> _sales     = [];

  @override
  void initState() { super.initState(); _fetchReports(); }

  void _applyFilter(String f) {
    final now = DateTime.now();
    setState(() => _filter = f);
    switch (f) {
      case 'Today':
        _from = DateTime(now.year, now.month, now.day); _to = now; _fetchReports(); break;
      case 'This Week':
        _from = now.subtract(Duration(days: now.weekday - 1)); _to = now; _fetchReports(); break;
      case 'This Month':
        _from = DateTime(now.year, now.month, 1); _to = now; _fetchReports(); break;
      case 'Custom':
        _pickRange(); break;
    }
  }

  Future<void> _pickRange() async {
    final p = await showDateRangePicker(
      context: context, firstDate: DateTime(2020), lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _from, end: _to),
      builder: (ctx, child) => Theme(
        data: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.green)),
        child: child!,
      ),
    );
    if (p != null) { setState(() { _from = p.start; _to = p.end; }); _fetchReports(); }
  }

  Future<void> _fetchReports() async {
    setState(() => _isLoading = true);
    String fmt(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
    try {
      final res = await http.get(
          Uri.parse('$apiUrl/api/sales?from_date=${fmt(_from)}&to_date=${fmt(_to)}'));
      if (res.statusCode == 200) {
        final items = json.decode(res.body)['data'] as List<dynamic>? ?? [];
        setState(() => _sales = items.map((s) => Sale.fromJson(s)).toList());
      }
    } catch (e) {
      debugPrint('Reports error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  // Only count Completed sales for totals (exclude returns)
  List<Sale> get _completed => _sales.where((s) => s.status == 'Completed').toList();
  int get _totalRevenue => _completed.fold(0, (s, x) => s + x.finalTotal);
  int get _totalProfit  => _completed.fold(0, (s, x) => s + x.profit);
  int get _totalSales   => _completed.length;

  void _showDetail(Sale sale) {
    showModalBottomSheet(
      context: context, isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.6,
        builder: (_, ctrl) => SingleChildScrollView(
          controller: ctrl, padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Sale #${sale.id}',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: sale.status == 'Return' ? Colors.red[50] : Colors.green[50],
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(sale.status, style: TextStyle(
                    color: sale.status == 'Return' ? Colors.red[800] : Colors.green[800],
                    fontSize: 12)),
              ),
            ]),
            const SizedBox(height: 4),
            Text(sale.date, style: TextStyle(color: Colors.grey[600], fontSize: 13)),
            const Divider(height: 24),
            ...sale.items.map((i) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.productDesc, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${i.qty}x PKR ${i.unitPrice}',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                ])),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('PKR ${i.subtotal}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Profit: PKR ${i.profit}',
                      style: TextStyle(color: Colors.teal[700], fontSize: 11)),
                ]),
              ]),
            )),
            const Divider(height: 24),
            if (sale.discountAmount > 0)
              _dRow('Discount', '- PKR ${sale.discountAmount}', Colors.orange[700]!),
            if (sale.carriageCharge > 0)
              _dRow('Carriage', '+ PKR ${sale.carriageCharge}', Colors.blue[700]!),
            _dRow('Final Total', 'PKR ${sale.finalTotal}', Colors.green[800]!,
                bold: true, size: 17),
            _dRow('Total Profit', 'PKR ${sale.profit}', Colors.teal[700]!),
            const SizedBox(height: 20),
          ]),
        ),
      ),
    );
  }

  Widget _dRow(String l, String v, Color c, {bool bold = false, double size = 14}) =>
      Padding(padding: const EdgeInsets.only(bottom: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(l, style: TextStyle(fontSize: size,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          Text(v, style: TextStyle(fontSize: size, color: c,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
        ]));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.grey[100],
    body: Column(children: [
      Container(
        color: Colors.white, padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Sales Reports',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: _filters.map((f) {
              final isSel = _filter == f;
              return Padding(padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label:         Text(f),
                  selected:      isSel,
                  selectedColor: Colors.green[800],
                  labelStyle:    TextStyle(color: isSel ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600),
                  onSelected:    (_) => _applyFilter(f),
                ));
            }).toList()),
          ),
          if (_filter == 'Custom') ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: _pickRange,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.green[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.green[200]!)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.date_range, size: 16, color: Colors.green[800]),
                  const SizedBox(width: 6),
                  Text(
                    '${_from.day}/${_from.month}/${_from.year}  →  ${_to.day}/${_to.month}/${_to.year}',
                    style: TextStyle(color: Colors.green[800], fontWeight: FontWeight.w600),
                  ),
                ]),
              ),
            ),
          ],
        ]),
      ),

      Expanded(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _sales.isEmpty
                ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.bar_chart, size: 80, color: Colors.grey[300]),
                    Text('No sales found for this period.',
                        style: TextStyle(color: Colors.grey[500], fontSize: 16)),
                  ]))
                : ListView(padding: const EdgeInsets.all(16), children: [
                    Row(children: [
                      _card('Total Sales', '$_totalSales', Icons.receipt, Colors.blue),
                      const SizedBox(width: 10),
                      _card('Revenue', 'PKR $_totalRevenue', Icons.payments, Colors.green),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      _card('Profit', 'PKR $_totalProfit', Icons.trending_up, Colors.teal),
                      const SizedBox(width: 10),
                      _card('Avg Sale',
                          _totalSales > 0 ? 'PKR ${(_totalRevenue / _totalSales).round()}' : 'N/A',
                          Icons.equalizer, Colors.orange),
                    ]),
                    const SizedBox(height: 20),
                    if (_totalRevenue > 0) ...[
                      const Text('Revenue vs Profit vs Cost',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(color: Colors.white,
                            borderRadius: BorderRadius.circular(12)),
                        child: Column(children: [
                          _bar('Revenue', _totalRevenue, _totalRevenue, Colors.green),
                          const SizedBox(height: 10),
                          _bar('Profit',  _totalProfit,  _totalRevenue, Colors.teal),
                          const SizedBox(height: 10),
                          _bar('Cost', _totalRevenue - _totalProfit, _totalRevenue, Colors.orange),
                        ]),
                      ),
                      const SizedBox(height: 20),
                    ],
                    const Text('All Transactions',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 8),
                    ..._sales.map((sale) => Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        onTap: () => _showDetail(sale),
                        leading: CircleAvatar(
                          backgroundColor: sale.status == 'Return'
                              ? Colors.red[50] : Colors.green[50],
                          child: Text('#${sale.id}', style: TextStyle(
                              color: sale.status == 'Return'
                                  ? Colors.red[800] : Colors.green[800],
                              fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                        title: Text(
                          '${sale.items.length} item(s)  •  ${sale.status}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(sale.date,
                            style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                        trailing: Column(
                          mainAxisAlignment:  MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('PKR ${sale.finalTotal}', style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15,
                                color: sale.status == 'Return'
                                    ? Colors.red[700] : Colors.green[800])),
                            Text('Profit: PKR ${sale.profit}',
                                style: TextStyle(fontSize: 11, color: Colors.teal[700])),
                          ],
                        ),
                      ),
                    )),
                  ]),
      ),
    ]),
  );

  Widget _card(String label, String value, IconData icon, MaterialColor color) =>
      Expanded(child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: Row(children: [
          Container(padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color[50], borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, color: color[700], size: 22)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: Colors.grey[600], fontSize: 11)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                overflow: TextOverflow.ellipsis),
          ])),
        ]),
      ));

  Widget _bar(String label, int value, int max, MaterialColor color) {
    final pct = max > 0 ? (value / max).clamp(0.0, 1.0) : 0.0;
    return Row(children: [
      SizedBox(width: 70, child: Text(label, style: const TextStyle(fontSize: 12))),
      Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: pct, minHeight: 16,
            backgroundColor: color[50],
            valueColor: AlwaysStoppedAnimation<Color>(color[600]!)))),
      const SizedBox(width: 10),
      SizedBox(width: 85, child: Text('PKR $value', textAlign: TextAlign.right,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color[700]))),
    ]);
  }
}