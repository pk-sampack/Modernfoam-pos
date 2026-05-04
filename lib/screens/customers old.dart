// lib/screens/customers.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import '../models.dart';
import '../utils.dart';

// ═══════════════════════════════════════════════════════════════
// CUSTOMER LIST SCREEN
// ═══════════════════════════════════════════════════════════════
class CustomerListScreen extends StatefulWidget {
  const CustomerListScreen({super.key});
  @override State<CustomerListScreen> createState() => _CustomerListScreenState();
}
class _CustomerListScreenState extends State<CustomerListScreen> {
  List<Customer> _all      = [];
  List<Customer> _filtered = [];
  bool           _loading  = true;
  final _searchCtrl = TextEditingController();

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/customers'));
      if (res.statusCode == 200) {
        final list = (json.decode(res.body)['data'] as List)
            .map((j) => Customer.fromJson(j)).toList();
        setState(() { _all = list; _applySearch(_searchCtrl.text); _loading = false; });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  void _applySearch(String q) {
    final lq = q.toLowerCase();
    setState(() => _filtered = _all.where((c) =>
        c.name.toLowerCase().contains(lq) ||
        c.phone.toLowerCase().contains(lq) ||
        c.city.toLowerCase().contains(lq)).toList());
  }

  int get _totalReceivable => _all.fold(0, (s, c) => s + c.balance);

  Future<void> _delete(Customer c) async {
    final ok = await showDialog<bool>(context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Customer'),
        content: Text('Delete "${c.name}"? Ledger history will also be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ]));
    if (ok != true) return;
    final res = await http.delete(Uri.parse('$kApiUrl/api/customers/${c.id}'));
    if (res.statusCode == 200 && mounted) {
      showSnack(context, 'Customer deleted.');
      _fetch();
    }
  }

  Color _balColor(int bal) => bal <= 0 ? Colors.green : bal < 5000 ? Colors.orange : Colors.red;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Customers'), actions: [
      if (AppSession.canViewAccounts)
        IconButton(
          icon: const Icon(Icons.account_balance_wallet, color: Colors.white),
          tooltip: 'Accounts Receivable',
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AccountsReceivableScreen()))),
    ]),
    floatingActionButton: FloatingActionButton.extended(
      backgroundColor: kGreen,
      icon: const Icon(Icons.person_add, color: Colors.white),
      label: const Text('Add Customer', style: TextStyle(color: Colors.white)),
      onPressed: () async {
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => const AddEditCustomerScreen()));
        _fetch();
      },
    ),
    body: Column(children: [
      if (!_loading && _all.isNotEmpty)
        Container(
          margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [Colors.indigo[700]!, Colors.indigo[400]!],
                begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            _bannerTile('Customers', '${_all.length}', Icons.people),
            _vDiv(),
            _bannerTile('With Balance',
                '${_all.where((c) => c.balance > 0).length}', Icons.account_balance_wallet),
            _vDiv(),
            _bannerTile('Total Receivable', 'PKR $_totalReceivable', Icons.payments),
          ]),
        ),
      Padding(padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _searchCtrl,
          onChanged: _applySearch,
          decoration: kField('🔍 Search by name, phone, city...').copyWith(
            filled: true, fillColor: Colors.grey[100],
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none)),
        )),
      Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _filtered.isEmpty
              ? Center(child: Text(
                  _searchCtrl.text.isEmpty ? 'No customers yet.' : 'No results.',
                  style: TextStyle(color: Colors.grey[500])))
              : RefreshIndicator(
                  onRefresh: _fetch,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _filtered.length,
                    itemBuilder: (_, i) {
                      final c  = _filtered[i];
                      final bc = _balColor(c.balance);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.push(context, MaterialPageRoute(
                              builder: (_) => CustomerLedgerScreen(customer: c))),
                          child: Padding(padding: const EdgeInsets.all(14),
                            child: Row(children: [
                              CircleAvatar(backgroundColor: Colors.indigo[50],
                                radius: 22,
                                child: Text(c.name.isNotEmpty ? c.name[0].toUpperCase() : '?',
                                    style: TextStyle(fontWeight: FontWeight.bold,
                                        color: Colors.indigo[700], fontSize: 18))),
                              const SizedBox(width: 12),
                              Expanded(child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(c.name,
                                    style: const TextStyle(fontWeight: FontWeight.bold,
                                        fontSize: 15)),
                                Text('${c.phone}${c.city.isNotEmpty ? "  ·  ${c.city}" : ""}',
                                    style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                              ])),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                      color: bc.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8)),
                                  child: Text('PKR ${c.balance}',
                                      style: TextStyle(color: bc,
                                          fontWeight: FontWeight.bold, fontSize: 13))),
                                if (c.creditLimit > 0) Text(
                                  'Limit: PKR ${c.creditLimit}',
                                  style: TextStyle(color: Colors.grey[500], fontSize: 10)),
                              ]),
                              const SizedBox(width: 4),
                              PopupMenuButton<String>(
                                icon: const Icon(Icons.more_vert, size: 20),
                                onSelected: (v) async {
                                  if (v == 'edit') {
                                    await Navigator.push(context, MaterialPageRoute(
                                        builder: (_) => AddEditCustomerScreen(customer: c)));
                                    _fetch();
                                  } else if (v == 'sales') {
                                    Navigator.push(context, MaterialPageRoute(
                                        builder: (_) => SaleByCustomerScreen(customer: c)));
                                  } else if (v == 'delete') {
                                    _delete(c);
                                  }
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(value: 'edit',
                                      child: Row(children: [
                                        Icon(Icons.edit, size: 16, color: Colors.blue),
                                        SizedBox(width: 8), Text('Edit')])),
                                  const PopupMenuItem(value: 'sales',
                                      child: Row(children: [
                                        Icon(Icons.receipt_long, size: 16, color: Colors.teal),
                                        SizedBox(width: 8), Text('Sales History')])),
                                  const PopupMenuItem(value: 'delete',
                                      child: Row(children: [
                                        Icon(Icons.delete, size: 16, color: Colors.red),
                                        SizedBox(width: 8),
                                        Text('Delete', style: TextStyle(color: Colors.red))])),
                                ],
                              ),
                            ])),
                        ));
                    }))),
    ]),
  );

  Widget _bannerTile(String label, String value, IconData icon) =>
      Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: Colors.white70, size: 16),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(color: Colors.white,
            fontWeight: FontWeight.bold, fontSize: 12),
            overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
      ]));

  Widget _vDiv() => Container(width: 1, height: 40,
      margin: const EdgeInsets.symmetric(horizontal: 4), color: Colors.white24);
}

// ═══════════════════════════════════════════════════════════════
// ADD / EDIT CUSTOMER SCREEN
// ═══════════════════════════════════════════════════════════════
class AddEditCustomerScreen extends StatefulWidget {
  final Customer? customer;
  const AddEditCustomerScreen({super.key, this.customer});
  @override State<AddEditCustomerScreen> createState() => _AddEditCustomerScreenState();
}
class _AddEditCustomerScreenState extends State<AddEditCustomerScreen> {
  final _nameCtrl  = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl  = TextEditingController();
  final _cityCtrl  = TextEditingController();
  final _limitCtrl = TextEditingController(text: '0');
  bool  _saving    = false;

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    if (c != null) {
      _nameCtrl.text  = c.name;
      _phoneCtrl.text = c.phone;
      _addrCtrl.text  = c.address;
      _cityCtrl.text  = c.city;
      _limitCtrl.text = '${c.creditLimit}';
    }
  }

  Future<void> _save() async {
    if (_nameCtrl.text.isEmpty) {
      showSnack(context, 'Customer name is required.', color: Colors.red); return;
    }
    setState(() => _saving = true);
    final body = json.encode({
      'name':         _nameCtrl.text.trim(),
      'phone':        _phoneCtrl.text.trim(),
      'address':      _addrCtrl.text.trim(),
      'city':         _cityCtrl.text.trim(),
      'credit_limit': int.tryParse(_limitCtrl.text) ?? 0,
    });
    try {
      final res = widget.customer == null
          ? await http.post(Uri.parse('$kApiUrl/api/customers'),
              headers: {'Content-Type': 'application/json'}, body: body)
          : await http.put(Uri.parse('$kApiUrl/api/customers/${widget.customer!.id}'),
              headers: {'Content-Type': 'application/json'}, body: body);
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Saved!');
        Navigator.pop(context);
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.customer == null ? 'Add Customer' : 'Edit Customer')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: kField('Customer Name *', icon: Icons.person),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: kField('Phone Number', icon: Icons.phone),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cityCtrl,
            decoration: kField('City', icon: Icons.location_city),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _addrCtrl,
            maxLines: 2,
            decoration: kField('Address', icon: Icons.home),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _limitCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: kField('Credit Limit (PKR, 0 = no limit)', icon: Icons.credit_card),
          ),
          const SizedBox(height: 8),
          Text(
            'Credit limit controls max outstanding balance for credit sales.',
            style: TextStyle(color: Colors.grey[500], fontSize: 12),
          ),
          const SizedBox(height: 24),
          _saving
              ? const Center(child: CircularProgressIndicator())
              : greenBtn('Save Customer', _save, icon: Icons.save),
        ],
      ),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════
// CUSTOMER LEDGER SCREEN
// ═══════════════════════════════════════════════════════════════
class CustomerLedgerScreen extends StatefulWidget {
  final Customer customer;
  const CustomerLedgerScreen({super.key, required this.customer});
  @override State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}
class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  List<LedgerEntry> _entries  = [];
  bool              _loading  = true;
  late Customer     _customer;

  @override void initState() {
    super.initState();
    _customer = widget.customer;
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final cRes = await http.get(Uri.parse('$kApiUrl/api/customers/${_customer.id}'));
      if (cRes.statusCode == 200) {
        _customer = Customer.fromJson(json.decode(cRes.body)['data'] ?? json.decode(cRes.body));
      }
      final res = await http.get(
          Uri.parse('$kApiUrl/api/customers/${_customer.id}/ledger'));
      if (res.statusCode == 200) {
        setState(() {
          _entries = (json.decode(res.body)['data'] as List)
              .map((j) => LedgerEntry.fromJson(j)).toList();
          _loading = false;
        });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  void _showRecordPayment() {
    final amtCtrl  = TextEditingController();
    final noteCtrl = TextEditingController();
    String method  = 'Cash';
    final dateCtrl = TextEditingController(
        text: DateTime.now().toIso8601String().substring(0, 10));

    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => Padding(
        padding: EdgeInsets.only(left: 20, right: 20, top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.payments, color: kGreen),
            const SizedBox(width: 8),
            Text('Record Payment — ${_customer.name}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 4),
          Text('Outstanding: PKR ${_customer.balance}',
              style: TextStyle(color: Colors.red[700], fontWeight: FontWeight.w600)),
          const SizedBox(height: 16),
          TextField(controller: dateCtrl,
              decoration: kField('Date', icon: Icons.calendar_today)),
          const SizedBox(height: 12),
          TextField(controller: amtCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: kField('Amount Received (PKR)', icon: Icons.money)),
          const SizedBox(height: 12),
          Row(children: ['Cash', 'Bank', 'Cheque'].map((m) {
            final sel = method == m;
            return Expanded(child: Padding(padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => setS(() => method = m),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: sel ? kGreen : Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey[300]!)),
                  child: Center(child: Text(m, style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: sel ? Colors.white : Colors.black87,
                      fontSize: 13)))))));
          }).toList()),
          const SizedBox(height: 12),
          TextField(controller: noteCtrl,
              decoration: kField('Notes (optional)', icon: Icons.note)),
          const SizedBox(height: 20),
          greenBtn('Confirm Payment', () async {
            final amt = int.tryParse(amtCtrl.text) ?? 0;
            if (amt <= 0) {
              showSnack(ctx, 'Enter a valid amount.', color: Colors.red); return;
            }
            final res = await http.post(
              Uri.parse('$kApiUrl/api/customers/${_customer.id}/payment'),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'date':   dateCtrl.text,
                'amount': amt,
                'method': method,
                'notes':  noteCtrl.text,
              }));
            if (res.statusCode == 200 && ctx.mounted) {
              Navigator.pop(ctx);
              showSnack(context, 'Payment of PKR $amt recorded.');
              _fetch();
            } else if (ctx.mounted) {
              showSnack(ctx, 'Failed to record payment.', color: Colors.red);
            }
          }, icon: Icons.check_circle),
        ]),
      )),
    );
  }

  Color _typeColor(String t) =>
      t == 'payment' ? Colors.green : t == 'return' ? Colors.orange : Colors.red;

  IconData _typeIcon(String t) =>
      t == 'payment' ? Icons.arrow_downward : t == 'return'
          ? Icons.assignment_return : Icons.arrow_upward;

  String _typeLabel(String t) =>
      t == 'payment' ? 'Payment' : t == 'return' ? 'Return' : 'Sale';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Ledger — ${_customer.name}'), actions: [
      IconButton(icon: const Icon(Icons.bar_chart, color: Colors.white),
        tooltip: 'Sale History',
        onPressed: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => SaleByCustomerScreen(customer: _customer)))),
    ]),
    body: Column(children: [
      Container(color: Colors.white, padding: const EdgeInsets.all(16),
        child: Row(children: [
          CircleAvatar(backgroundColor: Colors.indigo[50], radius: 28,
            child: Text(_customer.name.isNotEmpty ? _customer.name[0].toUpperCase() : '?',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold,
                    color: Colors.indigo[700]))),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_customer.name, style: const TextStyle(
                fontWeight: FontWeight.bold, fontSize: 17)),
            if (_customer.phone.isNotEmpty)
              Text(_customer.phone, style: TextStyle(color: Colors.grey[600], fontSize: 13)),
            if (_customer.city.isNotEmpty)
              Text(_customer.city, style: TextStyle(color: Colors.grey[500], fontSize: 12)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Text('Balance', style: TextStyle(color: Colors.grey, fontSize: 11)),
            Text('PKR ${_customer.balance}',
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold,
                    color: _customer.balance <= 0 ? Colors.green : Colors.red[700])),
            if (_customer.creditLimit > 0) Text(
              'Limit: PKR ${_customer.creditLimit}',
              style: TextStyle(color: Colors.grey[500], fontSize: 11)),
          ]),
        ])),
      const Divider(height: 1),
      Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.receipt_long, size: 64, color: Colors.grey[200]),
                    const SizedBox(height: 12),
                    Text('No transactions yet.',
                        style: TextStyle(color: Colors.grey[500])),
                  ]))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: _entries.length,
                  itemBuilder: (_, i) {
                    final e  = _entries[i];
                    final tc = _typeColor(e.entryType);
                    final isSale = e.entryType == 'sale';
                    return Card(margin: const EdgeInsets.only(bottom: 6),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      child: Padding(padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          Container(width: 36, height: 36,
                            decoration: BoxDecoration(
                                color: tc.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8)),
                            child: Icon(_typeIcon(e.entryType), color: tc, size: 18)),
                          const SizedBox(width: 12),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(e.description,
                                style: const TextStyle(fontWeight: FontWeight.w600,
                                    fontSize: 13),
                                overflow: TextOverflow.ellipsis),
                            Text('${_typeLabel(e.entryType)}  ·  ${e.date}',
                                style: TextStyle(color: Colors.grey[500], fontSize: 11)),
                          ])),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(
                              '${isSale ? "+ " : "- "}PKR ${e.amount}',
                              style: TextStyle(fontWeight: FontWeight.bold,
                                  color: tc, fontSize: 14)),
                            Text('Bal: PKR ${e.runningBalance}',
                                style: TextStyle(color: Colors.grey[500], fontSize: 10)),
                          ]),
                        ])));
                  })),
      if (_customer.balance > 0)
        Container(padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 8, offset: const Offset(0, -3))]),
          child: SafeArea(child: greenBtn(
            'Record Payment  —  PKR ${_customer.balance} outstanding',
            _showRecordPayment,
            icon: Icons.payments,
          ))),
    ]),
  );
}

// ═══════════════════════════════════════════════════════════════
// SALE BY CUSTOMER SCREEN
// ═══════════════════════════════════════════════════════════════
class SaleByCustomerScreen extends StatefulWidget {
  final Customer customer;
  const SaleByCustomerScreen({super.key, required this.customer});
  @override State<SaleByCustomerScreen> createState() => _SaleByCustomerScreenState();
}
class _SaleByCustomerScreenState extends State<SaleByCustomerScreen> {
  List<Sale> _sales   = [];
  bool       _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(
          Uri.parse('$kApiUrl/api/sales?customer_id=${widget.customer.id}'));
      if (res.statusCode == 200) {
        setState(() {
          _sales   = (json.decode(res.body)['data'] as List)
              .map((j) => Sale.fromJson(j)).toList();
          _loading = false;
        });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  List<Sale> get _completed => _sales.where((s) => s.status == 'Completed').toList();
  int get _totalRevenue     => _completed.fold(0, (s, x) => s + x.finalTotal);
  int get _creditSales      => _completed
      .where((s) => s.paymentType == 'Credit').fold(0, (s, x) => s + x.finalTotal);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Sales — ${widget.customer.name}')),
    body: Column(children: [
      if (!_loading && _sales.isNotEmpty)
        Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(12),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6, offset: const Offset(0, 2))]),
          child: Row(children: [
            _sumTile('Total Sales', '${_completed.length}', Colors.blue),
            _sumTile('Revenue', 'PKR $_totalRevenue', Colors.green),
            _sumTile('Credit', 'PKR $_creditSales', Colors.orange),
          ]),
        ),
      Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _sales.isEmpty
              ? Center(child: Text('No sales for ${widget.customer.name}.',
                  style: TextStyle(color: Colors.grey[500])))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _sales.length,
                  itemBuilder: (_, i) {
                    final s  = _sales[i];
                    final isCredit = s.paymentType == 'Credit';
                    final isReturn = s.status == 'Return';
                    return Card(margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isReturn
                              ? Colors.orange[50] : Colors.green[50],
                          child: Text('#${s.id}',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold,
                                  color: isReturn ? Colors.orange[700] : kGreen))),
                        title: Text('${s.items.length} item(s)  ·  ${s.status}',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Row(children: [
                          Text(s.date),
                          if (isCredit) ...[
                            const SizedBox(width: 8),
                            Container(padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: Colors.orange[50],
                                  borderRadius: BorderRadius.circular(4)),
                              child: Text('Credit', style: TextStyle(
                                  fontSize: 10, color: Colors.orange[700],
                                  fontWeight: FontWeight.bold))),
                          ],
                        ]),
                        trailing: Text('PKR ${s.finalTotal}',
                            style: TextStyle(fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: isReturn ? Colors.orange[700] : kGreen)),
                      ));
                  })),
    ]),
  );

  Widget _sumTile(String l, String v, MaterialColor c) =>
      Expanded(child: Column(children: [
        Text(v, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14,
            color: c[700]), overflow: TextOverflow.ellipsis),
        Text(l, style: TextStyle(color: Colors.grey[600], fontSize: 11)),
      ]));
}

// ═══════════════════════════════════════════════════════════════
// ACCOUNTS RECEIVABLE SCREEN
// ═══════════════════════════════════════════════════════════════
class AccountsReceivableScreen extends StatefulWidget {
  const AccountsReceivableScreen({super.key});
  @override State<AccountsReceivableScreen> createState() =>
      _AccountsReceivableScreenState();
}
class _AccountsReceivableScreenState extends State<AccountsReceivableScreen> {
  List<Customer> _customers = [];
  bool           _loading   = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(
          Uri.parse('$kApiUrl/api/customers?has_balance=true'));
      if (res.statusCode == 200) {
        setState(() {
          _customers = (json.decode(res.body)['data'] as List)
              .map((j) => Customer.fromJson(j))
              .where((c) => c.balance > 0)
              .toList()
              ..sort((a, b) => b.balance.compareTo(a.balance));
          _loading = false;
        });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  int get _totalReceivable => _customers.fold(0, (s, c) => s + c.balance);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Accounts Receivable')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
      Container(margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: [Colors.orange[700]!, Colors.orange[400]!],
              begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(14)),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Total Outstanding', style: TextStyle(color: Colors.white70,
                fontSize: 13)),
            Text('PKR $_totalReceivable', style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold, fontSize: 24)),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Text('Customers', style: TextStyle(color: Colors.white70, fontSize: 13)),
            Text('${_customers.length}', style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold, fontSize: 24)),
          ]),
        ])),
      Expanded(child: _customers.isEmpty
          ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_circle, size: 72, color: Colors.green[200]),
                const SizedBox(height: 12),
                const Text('All accounts settled!',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text('No outstanding balances.',
                    style: TextStyle(color: Colors.grey[500])),
              ]))
          : RefreshIndicator(
              onRefresh: _fetch,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _customers.length,
                itemBuilder: (_, i) {
                  final c   = _customers[i];
                  final pct = c.creditLimit > 0
                      ? (c.balance / c.creditLimit).clamp(0.0, 1.0) : 0.0;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.push(context, MaterialPageRoute(
                          builder: (_) => CustomerLedgerScreen(customer: c)))
                          .then((_) => _fetch()),
                      child: Padding(padding: const EdgeInsets.all(14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                          Row(children: [
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(c.name, style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15)),
                              Text(c.phone, style: TextStyle(
                                  color: Colors.grey[600], fontSize: 12)),
                            ])),
                            Text('PKR ${c.balance}',
                                style: TextStyle(fontWeight: FontWeight.bold,
                                    fontSize: 18, color: Colors.red[700])),
                          ]),
                          if (c.creditLimit > 0) ...[
                            const SizedBox(height: 8),
                            Row(children: [
                              Expanded(child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(value: pct, minHeight: 6,
                                    backgroundColor: Colors.grey[200],
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                        pct > 0.8 ? Colors.red : Colors.orange)))),
                              const SizedBox(width: 8),
                              Text('${(pct * 100).toInt()}% of limit',
                                  style: TextStyle(fontSize: 10,
                                      color: Colors.grey[500])),
                            ]),
                          ],
                          const SizedBox(height: 8),
                          Align(alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              icon: const Icon(Icons.payments, size: 16),
                              label: const Text('Record Payment'),
                              style: TextButton.styleFrom(foregroundColor: kGreen),
                              onPressed: () => Navigator.push(context,
                                  MaterialPageRoute(builder: (_) =>
                                      CustomerLedgerScreen(customer: c)))
                                  .then((_) => _fetch()),
                            )),
                        ])),
                    ));
                }))),
    ]),
  );
}