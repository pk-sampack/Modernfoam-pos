// lib/screens/accounting/vendors.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../../utils.dart';
import '../../models.dart';

// ═══════════════════════════════════════════════════════════════
// VENDORS LIST SCREEN
// ═══════════════════════════════════════════════════════════════
class VendorsScreen extends StatefulWidget {
  const VendorsScreen({super.key});

  @override
  State<VendorsScreen> createState() => _VendorsScreenState();
}

class _VendorsScreenState extends State<VendorsScreen> {
  List<dynamic> _vendors = [];
  bool _loading = true;
  final _searchCtrl = TextEditingController();
  List<dynamic> _filteredVendors = [];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/vendors'));
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _vendors = json.decode(res.body)['data'] ?? [];
          _filteredVendors = _vendors;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _filterVendors(String query) {
    final q = query.toLowerCase();
    setState(() {
      _filteredVendors = _vendors.where((v) {
        final name = (v['name'] ?? '').toString().toLowerCase();
        final phone = (v['phone'] ?? '').toString().toLowerCase();
        final code = (v['vendor_code'] ?? '').toString().toLowerCase();
        return name.contains(q) || phone.contains(q) || code.contains(q);
      }).toList();
    });
  }

  int get _totalPayable => _filteredVendors.fold(0, (sum, v) => sum + (v['balance'] as int? ?? 0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vendors / Suppliers'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: _fetch,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kGreen,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Add Vendor', style: TextStyle(color: Colors.white)),
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AddEditVendorScreen()),
          );
          _fetch();
        },
      ),
      body: Column(
        children: [
          // Summary Card
          if (!_loading && _filteredVendors.isNotEmpty)
            Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.blue.shade700, Colors.blue.shade400],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Total Vendors',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      Text(
                        '${_filteredVendors.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 24,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Total Payable',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      Text(
                        'PKR $_totalPayable',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 24,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          // Search Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _filterVendors,
              decoration: kField('🔍 Search by name, phone, code...').copyWith(
                filled: true,
                fillColor: Colors.grey.shade100,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Vendors List
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filteredVendors.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.business, size: 64, color: Colors.grey.shade300),
                            const SizedBox(height: 12),
                            Text(
                              _searchCtrl.text.isEmpty
                                  ? 'No vendors added yet.'
                                  : 'No vendors found.',
                              style: TextStyle(color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _fetch,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _filteredVendors.length,
                          itemBuilder: (_, i) {
                            final v = _filteredVendors[i];
                            final balance = v['balance'] as int? ?? 0;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => VendorLedgerScreen(vendor: v),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: Colors.blue.shade50,
                                        radius: 24,
                                        child: Text(
                                          v['name'].isNotEmpty
                                              ? v['name'][0].toUpperCase()
                                              : '?',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.blue.shade700,
                                            fontSize: 18,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              v['name'] ?? '',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15,
                                              ),
                                            ),
                                            Text(
                                              v['vendor_code'] ?? '',
                                              style: TextStyle(
                                                color: Colors.grey.shade600,
                                                fontSize: 11,
                                              ),
                                            ),
                                            if (v['phone'] != null && v['phone'].isNotEmpty)
                                              Text(
                                                v['phone'],
                                                style: TextStyle(
                                                  color: Colors.grey.shade600,
                                                  fontSize: 12,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: balance > 0
                                                  ? Colors.red.shade50
                                                  : Colors.green.shade50,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              'PKR ${balance.abs()}',
                                              style: TextStyle(
                                                color: balance > 0
                                                    ? Colors.red.shade700
                                                    : Colors.green.shade700,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                          if (v['credit_limit'] != null && v['credit_limit'] > 0)
                                            Text(
                                              'Limit: PKR ${v['credit_limit']}',
                                              style: TextStyle(
                                                color: Colors.grey.shade500,
                                                fontSize: 10,
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(width: 4),
                                      PopupMenuButton<String>(
                                        icon: const Icon(Icons.more_vert, size: 20),
                                        onSelected: (value) async {
                                          if (value == 'edit') {
                                            await Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => AddEditVendorScreen(vendor: v),
                                              ),
                                            );
                                            _fetch();
                                          } else if (value == 'bill') {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => CreateBillScreen(vendor: v),
                                              ),
                                            );
                                          } else if (value == 'payment') {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => RecordVendorPaymentScreen(vendor: v),
                                              ),
                                            ).then((_) => _fetch());
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(
                                            value: 'edit',
                                            child: Row(children: [
                                              Icon(Icons.edit, size: 16, color: Colors.blue),
                                              SizedBox(width: 8),
                                              Text('Edit'),
                                            ]),
                                          ),
                                          const PopupMenuItem(
                                            value: 'bill',
                                            child: Row(children: [
                                              Icon(Icons.receipt, size: 16, color: Colors.orange),
                                              SizedBox(width: 8),
                                              Text('Add Bill'),
                                            ]),
                                          ),
                                          const PopupMenuItem(
                                            value: 'payment',
                                            child: Row(children: [
                                              Icon(Icons.payments, size: 16, color: Colors.green),
                                              SizedBox(width: 8),
                                              Text('Record Payment'),
                                            ]),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// ADD / EDIT VENDOR SCREEN
// ═══════════════════════════════════════════════════════════════
class AddEditVendorScreen extends StatefulWidget {
  final dynamic vendor;
  const AddEditVendorScreen({super.key, this.vendor});

  @override
  State<AddEditVendorScreen> createState() => _AddEditVendorScreenState();
}

class _AddEditVendorScreenState extends State<AddEditVendorScreen> {
  final _nameCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();
  final _termsCtrl = TextEditingController();
  final _limitCtrl = TextEditingController(text: '0');
  final _openingCtrl = TextEditingController(text: '0');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final v = widget.vendor;
    if (v != null) {
      _nameCtrl.text = v['name'] ?? '';
      _contactCtrl.text = v['contact_person'] ?? '';
      _phoneCtrl.text = v['phone'] ?? '';
      _emailCtrl.text = v['email'] ?? '';
      _addressCtrl.text = v['address'] ?? '';
      _cityCtrl.text = v['city'] ?? '';
      _taxCtrl.text = v['tax_id'] ?? '';
      _termsCtrl.text = v['payment_terms'] ?? '';
      _limitCtrl.text = (v['credit_limit'] ?? 0).toString();
      _openingCtrl.text = (v['opening_balance'] ?? 0).toString();
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _contactCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _taxCtrl.dispose();
    _termsCtrl.dispose();
    _limitCtrl.dispose();
    _openingCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.isEmpty) {
      showSnack(context, 'Vendor name is required.', color: Colors.red);
      return;
    }
    setState(() => _saving = true);
    final body = json.encode({
      'name': _nameCtrl.text.trim(),
      'contact_person': _contactCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim(),
      'email': _emailCtrl.text.trim(),
      'address': _addressCtrl.text.trim(),
      'city': _cityCtrl.text.trim(),
      'tax_id': _taxCtrl.text.trim(),
      'payment_terms': _termsCtrl.text.trim(),
      'credit_limit': int.tryParse(_limitCtrl.text) ?? 0,
      'opening_balance': int.tryParse(_openingCtrl.text) ?? 0,
    });
    try {
      final res = widget.vendor == null
          ? await http.post(
              Uri.parse('$kApiUrl/api/vendors'),
              headers: {'Content-Type': 'application/json'},
              body: body,
            )
          : await http.put(
              Uri.parse('$kApiUrl/api/vendors/${widget.vendor['id']}'),
              headers: {'Content-Type': 'application/json'},
              body: body,
            );
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Vendor saved!');
        Navigator.pop(context);
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.vendor == null ? 'Add Vendor' : 'Edit Vendor'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: kField('Vendor Name *', icon: Icons.business),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contactCtrl,
              decoration: kField('Contact Person', icon: Icons.person),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: kField('Phone Number', icon: Icons.phone),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: kField('Email', icon: Icons.email),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cityCtrl,
              decoration: kField('City', icon: Icons.location_city),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _addressCtrl,
              maxLines: 2,
              decoration: kField('Address', icon: Icons.home),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _taxCtrl,
              decoration: kField('Tax ID / NTN', icon: Icons.numbers),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _termsCtrl,
              decoration: kField('Payment Terms', icon: Icons.schedule),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _limitCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: kField('Credit Limit (PKR)', icon: Icons.credit_card),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _openingCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: kField('Opening Balance (PKR)', icon: Icons.account_balance),
            ),
            const SizedBox(height: 24),
            _saving
                ? const Center(child: CircularProgressIndicator())
                : greenBtn('Save Vendor', _save, icon: Icons.save),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// VENDOR LEDGER SCREEN
// ═══════════════════════════════════════════════════════════════
class VendorLedgerScreen extends StatefulWidget {
  final dynamic vendor;
  const VendorLedgerScreen({super.key, required this.vendor});

  @override
  State<VendorLedgerScreen> createState() => _VendorLedgerScreenState();
}

class _VendorLedgerScreenState extends State<VendorLedgerScreen> {
  List<dynamic> _transactions = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('$kApiUrl/api/vendors/${widget.vendor['id']}/ledger'),
      );
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _transactions = json.decode(res.body)['data'] ?? [];
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final balance = _transactions.isNotEmpty
        ? _transactions.first['running_balance'] as int? ?? 0
        : widget.vendor['opening_balance'] as int? ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text('Ledger — ${widget.vendor['name']}'),
      ),
      body: Column(
        children: [
          // Vendor Info Card
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: Colors.blue.shade50,
                  radius: 28,
                  child: Text(
                    widget.vendor['name'].isNotEmpty
                        ? widget.vendor['name'][0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue.shade700,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.vendor['name'] ?? '',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      if (widget.vendor['phone'] != null)
                        Text(
                          widget.vendor['phone'],
                          style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                        ),
                      if (widget.vendor['vendor_code'] != null)
                        Text(
                          widget.vendor['vendor_code'],
                          style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      'Balance',
                      style: TextStyle(color: Colors.grey, fontSize: 11),
                    ),
                    Text(
                      'PKR ${balance.abs()}',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: balance > 0 ? Colors.red.shade700 : Colors.green.shade700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Transactions List
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _transactions.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.receipt_long, size: 64, color: Colors.grey.shade200),
                            const SizedBox(height: 12),
                            Text(
                              'No transactions yet.',
                              style: TextStyle(color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _transactions.length,
                        itemBuilder: (_, i) {
                          final t = _transactions[i];
                          final isBill = t['transaction_type'] == 'bill';
                          final amount = t['amount'] as int? ?? 0;
                          return Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: isBill
                                          ? Colors.red.shade50
                                          : Colors.green.shade50,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      isBill ? Icons.receipt : Icons.payments,
                                      color: isBill
                                          ? Colors.red.shade700
                                          : Colors.green.shade700,
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          t['description'] ?? (isBill ? 'Bill' : 'Payment'),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                        Text(
                                          '${t['transaction_type'] == 'bill' ? 'Bill' : 'Payment'} · ${t['date']}',
                                          style: TextStyle(
                                            color: Colors.grey.shade500,
                                            fontSize: 11,
                                          ),
                                        ),
                                        if (t['reference_no'] != null)
                                          Text(
                                            'Ref: ${t['reference_no']}',
                                            style: TextStyle(
                                              color: Colors.grey.shade500,
                                              fontSize: 10,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '${isBill ? "+ " : "- "}PKR $amount',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: isBill ? Colors.red : Colors.green,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        'Bal: PKR ${t['running_balance']}',
                                        style: TextStyle(
                                          color: Colors.grey.shade500,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          // Action Buttons
          if (balance > 0)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: SafeArea(
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.receipt),
                        label: const Text('Add Bill'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CreateBillScreen(vendor: widget.vendor),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.payments, color: Colors.white),
                        label: const Text('Record Payment', style: TextStyle(color: Colors.white)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kGreen,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RecordVendorPaymentScreen(vendor: widget.vendor),
                          ),
                        ).then((_) => _fetch()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// CREATE BILL SCREEN
// ═══════════════════════════════════════════════════════════════
class CreateBillScreen extends StatefulWidget {
  final dynamic vendor;
  const CreateBillScreen({super.key, required this.vendor});

  @override
  State<CreateBillScreen> createState() => _CreateBillScreenState();
}

class _CreateBillScreenState extends State<CreateBillScreen> {
  final _billDateCtrl = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  final _dueDateCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final List<Map<String, dynamic>> _items = [];
  bool _saving = false;

  void _addItem() {
    final amountCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Add Bill Item'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: descCtrl,
              decoration: kField('Description'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: kField('Qty'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: kField('Unit Price'),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final qty = int.tryParse(qtyCtrl.text) ?? 1;
              final price = int.tryParse(priceCtrl.text) ?? 0;
              setState(() {
                _items.add({
                  'description': descCtrl.text,
                  'quantity': qty,
                  'unit_price': price,
                  'amount': qty * price,
                });
              });
              Navigator.pop(context);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  int get _total => _items.fold(0, (sum, item) => sum + (item['amount'] as int));

  Future<void> _save() async {
    if (_items.isEmpty) {
      showSnack(context, 'Add at least one item.', color: Colors.red);
      return;
    }
    setState(() => _saving = true);
    final payload = {
      'vendor_id': widget.vendor['id'],
      'bill_date': _billDateCtrl.text,
      'due_date': _dueDateCtrl.text,
      'description': _descCtrl.text,
      'items': _items,
      'created_by': AppSession.userId,
    };
    try {
      final res = await http.post(
        Uri.parse('$kApiUrl/api/bills'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(payload),
      );
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Bill created!');
        Navigator.pop(context);
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Create Bill — ${widget.vendor['name']}')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _billDateCtrl,
                  decoration: kField('Bill Date', icon: Icons.calendar_today),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _dueDateCtrl,
                  decoration: kField('Due Date (optional)', icon: Icons.event),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: kField('Description / Notes', icon: Icons.note),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Items',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add Item'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kGreen,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      onPressed: _addItem,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_items.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: const Center(
                      child: Text('No items added. Tap "Add Item" to start.'),
                    ),
                  )
                else
                  ..._items.asMap().entries.map((e) {
                    final item = e.value;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(item['description'] ?? 'Item'),
                        subtitle: Text('${item['quantity']} x PKR ${item['unit_price']}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'PKR ${item['amount']}',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red, size: 18),
                              onPressed: () => setState(() => _items.removeAt(e.key)),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.white,
            child: SafeArea(
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Amount',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        'PKR $_total',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 20,
                          color: kGreen,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _saving
                      ? const Center(child: CircularProgressIndicator())
                      : greenBtn('Save Bill', _save, icon: Icons.save),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// RECORD VENDOR PAYMENT SCREEN
// ═══════════════════════════════════════════════════════════════
class RecordVendorPaymentScreen extends StatefulWidget {
  final dynamic vendor;
  const RecordVendorPaymentScreen({super.key, required this.vendor});

  @override
  State<RecordVendorPaymentScreen> createState() => _RecordVendorPaymentScreenState();
}

class _RecordVendorPaymentScreenState extends State<RecordVendorPaymentScreen> {
  final _dateCtrl = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  final _amountCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _method = 'Cash';
  bool _saving = false;

  Future<void> _save() async {
    if (_amountCtrl.text.isEmpty) {
      showSnack(context, 'Enter amount.', color: Colors.red);
      return;
    }
    setState(() => _saving = true);
    final payload = {
      'vendor_id': widget.vendor['id'],
      'date': _dateCtrl.text,
      'amount': int.tryParse(_amountCtrl.text) ?? 0,
      'payment_method': _method,
      'reference_no': _refCtrl.text,
      'description': _descCtrl.text,
      'created_by': AppSession.userId,
    };
    try {
      final res = await http.post(
        Uri.parse('$kApiUrl/api/vendor-payments'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(payload),
      );
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Payment recorded!');
        Navigator.pop(context);
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Record Payment — ${widget.vendor['name']}'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _dateCtrl,
              decoration: kField('Date', icon: Icons.calendar_today),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: kField('Amount (PKR)', icon: Icons.money),
            ),
            const SizedBox(height: 16),
            sectionTitle('Payment Method'),
            Wrap(
              spacing: 8,
              children: ['Cash', 'Bank', 'Cheque'].map((m) {
                return ChoiceChip(
                  label: Text(m),
                  selected: _method == m,
                  selectedColor: kGreen,
                  onSelected: (_) => setState(() => _method = m),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _refCtrl,
              decoration: kField('Reference No (optional)', icon: Icons.receipt),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descCtrl,
              maxLines: 2,
              decoration: kField('Description (optional)', icon: Icons.note),
            ),
            const SizedBox(height: 24),
            _saving
                ? const Center(child: CircularProgressIndicator())
                : greenBtn('Record Payment', _save, icon: Icons.payments),
          ],
        ),
      ),
    );
  }
}