// lib/screens/reports.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import '../models.dart';
import '../utils.dart';
import 'pos.dart';
import 'customers.dart';
import 'users.dart';

// ═══════════════════════════════════════════════════════════════
// ACCOUNTS SCREEN (Expenses + monthly summary)
// ═══════════════════════════════════════════════════════════════
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});
  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tab;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Accounts'),
          bottom: TabBar(
              controller: _tab,
              indicatorColor: Colors.white,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white60,
              tabs: const [
                Tab(icon: Icon(Icons.receipt_long), text: 'Expenses'),
                Tab(
                    icon: Icon(Icons.local_shipping),
                    text: 'Payable (Suppliers)'),
              ]),
        ),
        body: TabBarView(controller: _tab, children: const [
          _ExpensesTab(),
          AccountsPayableScreen(),
        ]),
      );
}

// ── Expenses Tab ─────────────────────────────────────────────
class _ExpensesTab extends StatefulWidget {
  const _ExpensesTab();
  @override
  State<_ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<_ExpensesTab> {
  List<Map<String, dynamic>> _expenses = [];
  int _totalExpenses = 0, _totalRevenue = 0, _totalCost = 0;
  bool _loading = true;

  final _dateCtrl = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 10));
  final _descCtrl = TextEditingController();
  final _amtCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final now = DateTime.now();
      final from = '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
      final to = now.toIso8601String().substring(0, 10);
      final eRes = await http
          .get(Uri.parse('$kApiUrl/api/expenses?from_date=$from&to_date=$to'));
      final sRes = await http
          .get(Uri.parse('$kApiUrl/api/sales?from_date=$from&to_date=$to'));
      if (eRes.statusCode == 200 && sRes.statusCode == 200) {
        final exps = json.decode(eRes.body)['data'] as List;

        // Calculate Revenue & Cost by subtracting returns
        final allSales = (json.decode(sRes.body)['data'] as List)
            .map((j) => Sale.fromJson(j))
            .toList();
        final completed =
            allSales.where((s) => s.status == 'Completed').toList();
        final returns = allSales.where((s) => s.status == 'Return').toList();

        setState(() {
          _expenses = exps.map((e) => Map<String, dynamic>.from(e)).toList();
          _totalExpenses =
              exps.fold(0, (s, e) => s + ((e['amount'] as num?)?.toInt() ?? 0));

          _totalRevenue = completed.fold(0, (s, x) => s + x.finalTotal) -
              returns.fold(0, (s, x) => s + x.finalTotal);

          _totalCost = completed.fold(
                  0,
                  (s, x) =>
                      s +
                      x.items.fold(
                          0, (ss, i) => ss + (i.costPrice * i.qty).round())) -
              returns.fold(
                  0,
                  (s, x) =>
                      s +
                      x.items.fold(
                          0, (ss, i) => ss + (i.costPrice * i.qty).round()));

          _loading = false;
        });
      }
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  Future<void> _addExpense() async {
    if (_descCtrl.text.isEmpty || _amtCtrl.text.isEmpty) {
      showSnack(context, 'Fill all fields.', color: Colors.red);
      return;
    }
    final payload = {
      'date': _dateCtrl.text,
      'description': _descCtrl.text,
      'amount': int.tryParse(_amtCtrl.text) ?? 0
    };
    final res = await http.post(Uri.parse('$kApiUrl/api/expenses'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(payload));
    if (!mounted) return;
    if (res.statusCode == 200) {
      _descCtrl.clear();
      _amtCtrl.clear();
      showSnack(context, 'Expense added.');
      _fetch();
    }
  }

  Future<void> _deleteExpense(int id) async {
    final res = await http.delete(Uri.parse('$kApiUrl/api/expenses/$id?user_id=${AppSession.userId}'));
    if (res.statusCode == 200) {
      _fetch();
    } else {
      final error = json.decode(res.body)['detail'] ?? 'Failed to delete expense.';
      if (mounted) showSnack(context, error, color: Colors.red);
    }
  }

  int get _grossProfit => _totalRevenue - _totalCost;
  int get _netProfit => _grossProfit - _totalExpenses;

  @override
  Widget build(BuildContext context) => _loading
      ? const Center(child: CircularProgressIndicator())
      : ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            _ac('Revenue', 'PKR $_totalRevenue', Colors.green),
            const SizedBox(width: 10),
            _ac('Gross Profit', 'PKR $_grossProfit', Colors.teal),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _ac('Expenses', 'PKR $_totalExpenses', Colors.red),
            const SizedBox(width: 10),
            _ac('Net Profit', 'PKR $_netProfit',
                _netProfit >= 0 ? Colors.green : Colors.red),
          ]),
          const SizedBox(height: 20),
          sectionTitle('Add Expense'),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _dateCtrl,
                    decoration: kField('Date', icon: Icons.calendar_today))),
            const SizedBox(width: 8),
            Expanded(
                flex: 2,
                child: TextField(
                    controller: _descCtrl, decoration: kField('Description'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: _amtCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: kField('Amount'))),
            IconButton(
                icon: const Icon(Icons.add_circle, color: kGreen, size: 32),
                onPressed: _addExpense),
          ]),
          const SizedBox(height: 16),
          sectionTitle('This Month\'s Expenses'),
          ..._expenses.map((e) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: const Icon(Icons.receipt, color: Colors.red),
                title: Text(e['description'] ?? ''),
                subtitle: Text(e['date'] ?? ''),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('PKR ${e['amount']}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                          fontSize: 15)),
                  IconButton(
                      icon:
                          const Icon(Icons.delete, color: Colors.red, size: 18),
                      onPressed: () => _deleteExpense(e['id'] as int)),
                ]),
              ))),
        ]);

  Widget _ac(String l, String v, MaterialColor c) => Expanded(
      child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2))
              ]),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l, style: TextStyle(color: Colors.grey[600], fontSize: 12)),
            const SizedBox(height: 4),
            Text(v,
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15, color: c[700]),
                overflow: TextOverflow.ellipsis),
          ])));
}

// ═══════════════════════════════════════════════════════════════
// ACCOUNTS PAYABLE SCREEN (Supplier payment tracking)
// ═══════════════════════════════════════════════════════════════
class AccountsPayableScreen extends StatefulWidget {
  const AccountsPayableScreen({super.key});
  @override
  State<AccountsPayableScreen> createState() => _AccountsPayableScreenState();
}

class _AccountsPayableScreenState extends State<AccountsPayableScreen> {
  List<PurchaseOrder> _pos = [];
  bool _loading = true;
  bool _unpaidOnly = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/purchase-orders'));
      if (res.statusCode == 200) {
        setState(() {
          final all = (json.decode(res.body)['data'] as List)
              .map((j) => PurchaseOrder.fromJson(j))
              .toList();
          _pos = _unpaidOnly
              ? all.where((p) => p.remainingAmount > 0).toList()
              : all;
          _loading = false;
        });
      }
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  int get _totalPayable => _pos.fold(0, (s, p) => s + p.remainingAmount);

  void _showPaymentSheet(PurchaseOrder po) {
    final amtCtrl = TextEditingController(text: '${po.remainingAmount}');
    final noteCtrl = TextEditingController();
    final dateCtrl = TextEditingController(
        text: DateTime.now().toIso8601String().substring(0, 10));
    String method = 'Cash';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => Padding(
                padding: EdgeInsets.only(
                    left: 20,
                    right: 20,
                    top: 20,
                    bottom: MediaQuery.of(ctx).viewInsets.bottom + 20),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pay Supplier — PO#${po.id}',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      Text(
                          '${po.supplier}  ·  Remaining: PKR ${po.remainingAmount}',
                          style:
                              TextStyle(color: Colors.grey[600], fontSize: 13)),
                      const SizedBox(height: 16),
                      TextField(
                          controller: dateCtrl,
                          decoration:
                              kField('Date', icon: Icons.calendar_today)),
                      const SizedBox(height: 12),
                      TextField(
                          controller: amtCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration:
                              kField('Amount (PKR)', icon: Icons.money)),
                      const SizedBox(height: 12),
                      Row(
                          children: ['Cash', 'Bank', 'Cheque'].map((m) {
                        final sel = method == m;
                        return Expanded(
                            child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: GestureDetector(
                                    onTap: () => setS(() => method = m),
                                    child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 10),
                                        decoration: BoxDecoration(
                                            color:
                                                sel ? kGreen : Colors.grey[100],
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                                color: Colors.grey[300]!)),
                                        child: Center(
                                            child: Text(m,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: sel
                                                        ? Colors.white
                                                        : Colors.black87,
                                                    fontSize: 13)))))));
                      }).toList()),
                      const SizedBox(height: 12),
                      TextField(
                          controller: noteCtrl,
                          decoration:
                              kField('Notes (optional)', icon: Icons.note)),
                      const SizedBox(height: 20),
                      greenBtn('Confirm Payment', () async {
                        final amt = int.tryParse(amtCtrl.text) ?? 0;
                        if (amt <= 0) {
                          showSnack(ctx, 'Enter a valid amount.',
                              color: Colors.red);
                          return;
                        }
                        final res = await http.post(
                            Uri.parse('$kApiUrl/api/supplier-payments'),
                            headers: {'Content-Type': 'application/json'},
                            body: json.encode({
                              'po_id': po.id,
                              'date': dateCtrl.text,
                              'amount': amt,
                              'method': method,
                              'notes': noteCtrl.text
                            }));
                        if (!ctx.mounted) return;
                        if (res.statusCode == 200) {
                          Navigator.pop(ctx);
                          if (!mounted) return;
                          showSnack(context, 'Payment of PKR $amt recorded.');
                          _fetch();
                        } else {
                          showSnack(ctx, 'Failed to record payment.',
                              color: Colors.red);
                        }
                      }, icon: Icons.check_circle),
                    ]),
              )),
    );
  }

  @override
  Widget build(BuildContext context) => _loading
      ? const Center(child: CircularProgressIndicator())
      : Column(children: [
          Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: [Colors.red[700]!, Colors.red[400]!],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(14)),
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Total Payable',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 13)),
                          Text('PKR $_totalPayable',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 24)),
                        ]),
                    Row(children: [
                      const Text('Unpaid only',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 12)),
                      Switch(
                          value: _unpaidOnly,
                          activeThumbColor: Colors.white,
                          activeTrackColor: Colors.red[300],
                          onChanged: (v) {
                            setState(() => _unpaidOnly = v);
                            _fetch();
                          }),
                    ]),
                  ])),
          Expanded(
              child: _pos.isEmpty
                  ? Center(
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                          Icon(Icons.check_circle,
                              size: 72, color: Colors.green[200]),
                          const SizedBox(height: 12),
                          Text(
                              _unpaidOnly
                                  ? 'All suppliers paid!'
                                  : 'No purchase orders.',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                        ]))
                  : RefreshIndicator(
                      onRefresh: _fetch,
                      child: ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          itemCount: _pos.length,
                          itemBuilder: (_, i) {
                            final po = _pos[i];
                            final isFullyPaid = po.remainingAmount <= 0;
                            final pct = po.totalCost > 0
                                ? (po.paidAmount / po.totalCost).clamp(0.0, 1.0)
                                : 0.0;
                            return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                                child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(children: [
                                            CircleAvatar(
                                                backgroundColor:
                                                    Colors.orange[50],
                                                child: Text('PO',
                                                    style: TextStyle(
                                                        color:
                                                            Colors.orange[800],
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 11))),
                                            const SizedBox(width: 12),
                                            Expanded(
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                  Text(
                                                      'PO#${po.id}  —  ${po.supplier}',
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 14)),
                                                  Text(po.date,
                                                      style: TextStyle(
                                                          color:
                                                              Colors.grey[600],
                                                          fontSize: 12)),
                                                ])),
                                            if (isFullyPaid)
                                              Icon(Icons.check_circle,
                                                  color: Colors.green[600],
                                                  size: 22)
                                            else
                                              Text('PKR ${po.remainingAmount}',
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 16,
                                                      color: Colors.red[700])),
                                          ]),
                                          const SizedBox(height: 10),
                                          Row(children: [
                                            Expanded(
                                                child: ClipRRect(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                    child: LinearProgressIndicator(
                                                        value: pct,
                                                        minHeight: 8,
                                                        backgroundColor:
                                                            Colors.grey[200],
                                                        valueColor:
                                                            AlwaysStoppedAnimation<
                                                                    Color>(
                                                                isFullyPaid
                                                                    ? Colors
                                                                        .green
                                                                    : Colors
                                                                        .orange)))),
                                            const SizedBox(width: 8),
                                            Text('${(pct * 100).toInt()}%',
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: Colors.grey[600],
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          ]),
                                          const SizedBox(height: 4),
                                          Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Text(
                                                    'Paid: PKR ${po.paidAmount}  /  Total: PKR ${po.totalCost}',
                                                    style: TextStyle(
                                                        color: Colors.grey[500],
                                                        fontSize: 11)),
                                                if (!isFullyPaid)
                                                  TextButton.icon(
                                                      icon: const Icon(
                                                          Icons.payments,
                                                          size: 16),
                                                      label: const Text('Pay'),
                                                      style:
                                                          TextButton.styleFrom(
                                                              foregroundColor:
                                                                  kGreen,
                                                              padding:
                                                                  EdgeInsets
                                                                      .zero),
                                                      onPressed: () =>
                                                          _showPaymentSheet(
                                                              po)),
                                              ]),
                                        ])));
                          }))),
        ]);
}

// ═══════════════════════════════════════════════════════════════
// REPORTS MENU SCREEN
// ═══════════════════════════════════════════════════════════════
class ReportsMenuScreen extends StatelessWidget {
  const ReportsMenuScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reports')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _tile(context, Icons.bar_chart, 'Sales Report', Colors.green,
              const SaleReportsScreen()),
          _tile(context, Icons.assignment_return, 'Sale Returns', Colors.orange,
              const SaleReturnScreen()),
          _tile(context, Icons.people_alt, 'Sales by Customer', Colors.indigo,
              const CustomerListScreen()),
          _tile(context, Icons.account_balance_wallet, 'Accounts Receivable',
              Colors.teal, const AccountsReceivableScreen()),
          _tile(context, Icons.trending_up, 'Profit & Loss', Colors.green,
              const ProfitLossScreen()),
          _tile(context, Icons.account_balance, 'Balance Sheet', Colors.blue,
              const BalanceSheetScreen()),
          _tile(context, Icons.money_off, 'Expenses', Colors.red,
              const AccountsScreen()),
        ]),
      );

  Widget _tile(BuildContext ctx, IconData icon, String label,
          MaterialColor color, Widget screen) =>
      Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: color[50], borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: color[700], size: 26)),
            title: Text(label,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () =>
                Navigator.push(ctx, MaterialPageRoute(builder: (_) => screen)),
          ));
}

// ═══════════════════════════════════════════════════════════════
// SALE REPORTS SCREEN
// ═══════════════════════════════════════════════════════════════
class SaleReportsScreen extends StatefulWidget {
  const SaleReportsScreen({super.key});
  @override
  State<SaleReportsScreen> createState() => _SaleReportsScreenState();
}

class _SaleReportsScreenState extends State<SaleReportsScreen> {
  String _filter = 'Today';
  final _filters = ['Today', 'This Week', 'This Month', 'Custom'];
  DateTime _from = DateTime.now(), _to = DateTime.now();
  bool _loading = false;
  List<Sale> _sales = [];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  void _applyFilter(String f) {
    final now = DateTime.now();
    setState(() => _filter = f);
    if (f == 'Today') {
      _from = DateTime(now.year, now.month, now.day);
      _to = now;
      _fetch();
    } else if (f == 'This Week') {
      _from = now.subtract(Duration(days: now.weekday - 1));
      _to = now;
      _fetch();
    } else if (f == 'This Month') {
      _from = DateTime(now.year, now.month, 1);
      _to = now;
      _fetch();
    } else {
      _pickRange();
    }
  }

  Future<void> _pickRange() async {
    final p = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime.now(),
        initialDateRange: DateTimeRange(start: _from, end: _to),
        builder: (ctx, child) => Theme(
            data: ThemeData(
                colorScheme: ColorScheme.fromSeed(seedColor: Colors.green)),
            child: child!));
    if (p != null) {
      setState(() {
        _from = p.start;
        _to = p.end;
      });
      _fetch();
    }
  }

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse(
          '$kApiUrl/api/sales?from_date=${_fmt(_from)}&to_date=${_fmt(_to)}'));
      if (res.statusCode == 200) {
        setState(() => _sales = (json.decode(res.body)['data'] as List)
            .map((j) => Sale.fromJson(j))
            .toList());
      }
    } catch (_) {
    } finally {
      setState(() => _loading = false);
    }
  }

  // Calculate Net Values
  List<Sale> get _done => _sales.where((s) => s.status == 'Completed').toList();
  List<Sale> get _returns => _sales.where((s) => s.status == 'Return').toList();

  int get _revenue =>
      _done.fold(0, (s, x) => s + x.finalTotal) -
      _returns.fold(0, (s, x) => s + x.finalTotal);

  int get _profit =>
      _done.fold(0, (s, x) => s + x.profit) -
      _returns.fold(0, (s, x) => s + x.profit);

  int get _creditAmt =>
      _done
          .where((s) => s.paymentType == 'Credit')
          .fold(0, (s, x) => s + x.finalTotal) -
      _returns
          .where((s) => s.paymentType == 'Credit')
          .fold(0, (s, x) => s + x.finalTotal);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sales Report')),
        body: Column(children: [
          Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                        children: _filters
                            .map((f) => Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                      label: Text(f),
                                      selected: _filter == f,
                                      selectedColor: kGreen,
                                      labelStyle: TextStyle(
                                          color: _filter == f
                                              ? Colors.white
                                              : Colors.black87,
                                          fontWeight: FontWeight.w600),
                                      onSelected: (_) => _applyFilter(f)),
                                ))
                            .toList())),
                if (_filter == 'Custom') ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                      onTap: _pickRange,
                      child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                              color: Colors.green[50],
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.green[200]!)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.date_range,
                                size: 16, color: kGreen),
                            const SizedBox(width: 6),
                            Text(
                                '${_from.day}/${_from.month}/${_from.year}  →  ${_to.day}/${_to.month}/${_to.year}',
                                style: const TextStyle(
                                    color: kGreen,
                                    fontWeight: FontWeight.w600)),
                          ]))),
                ],
              ])),
          Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _done.isEmpty && _returns.isEmpty
                      ? const Center(child: Text('No sales found.'))
                      : ListView(padding: const EdgeInsets.all(14), children: [
                          Row(children: [
                            _sc('Sales', '${_done.length}', Icons.receipt,
                                Colors.blue),
                            const SizedBox(width: 10),
                            _sc('Revenue', 'PKR $_revenue', Icons.payments,
                                Colors.green),
                          ]),
                          const SizedBox(height: 10),
                          Row(children: [
                            _sc('Profit', 'PKR $_profit', Icons.trending_up,
                                Colors.teal),
                            const SizedBox(width: 10),
                            _sc('Credit', 'PKR $_creditAmt', Icons.credit_score,
                                Colors.orange),
                          ]),
                          const SizedBox(height: 16),
                          if (_revenue > 0) ...[
                            Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12)),
                                child: Column(children: [
                                  _bar('Revenue', _revenue, _revenue,
                                      Colors.green),
                                  const SizedBox(height: 8),
                                  _bar(
                                      'Profit', _profit, _revenue, Colors.teal),
                                  const SizedBox(height: 8),
                                  _bar('Cost', _revenue - _profit, _revenue,
                                      Colors.orange),
                                  if (_creditAmt > 0) ...[
                                    const SizedBox(height: 8),
                                    _bar('Credit', _creditAmt, _revenue,
                                        Colors.purple),
                                  ],
                                ])),
                            const SizedBox(height: 16),
                          ],
                          const Text('Transactions',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: 8),
                          ..._sales.map((s) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              child: ListTile(
                                leading: CircleAvatar(
                                    backgroundColor: Colors.green[50],
                                    child: Text('#${s.id}',
                                        style: const TextStyle(
                                            color: kGreen,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11))),
                                title: Text(
                                    '${s.items.length} item(s)  •  ${s.status}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                subtitle: Row(children: [
                                  Text(s.date),
                                  if (s.customerName != null) ...[
                                    const SizedBox(width: 6),
                                    Text('·  ${s.customerName}',
                                        style: TextStyle(
                                            color: Colors.indigo[600],
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600)),
                                  ],
                                  if (s.paymentType == 'Credit') ...[
                                    const SizedBox(width: 6),
                                    Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                            color: Colors.orange[50],
                                            borderRadius:
                                                BorderRadius.circular(4)),
                                        child: Text('Credit',
                                            style: TextStyle(
                                                fontSize: 9,
                                                color: Colors.orange[700],
                                                fontWeight: FontWeight.bold))),
                                  ],
                                ]),
                                trailing: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      // Show minus sign if it's a Return
                                      Text(
                                          '${s.status == 'Return' ? "- " : ""}PKR ${s.finalTotal}',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: s.status == 'Return'
                                                  ? Colors.red
                                                  : kGreen)),
                                      Text('P: PKR ${s.profit}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: Colors.teal[700])),
                                    ]),
                                onTap: () => _showDetail(s),
                              ))),
                        ])),
        ]),
      );

  void _showDetail(Sale s) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          builder: (_, ctrl) => SingleChildScrollView(
              controller: ctrl,
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sale #${s.id}  —  ${s.status}',
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                    Text(
                        '${s.date}${s.customerName != null ? "  ·  ${s.customerName}" : ""}',
                        style: TextStyle(color: Colors.grey[600])),
                    if (s.paymentType == 'Credit')
                      Container(
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                              color: Colors.orange[50],
                              borderRadius: BorderRadius.circular(8)),
                          child: Text(
                              '💳 Credit Sale — balance added to customer account',
                              style: TextStyle(
                                  color: Colors.orange[800], fontSize: 12))),
                    const Divider(height: 20),
                    ...s.items.map((i) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(children: [
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(i.productDesc,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                Text('${i.qty}x PKR ${i.unitPrice}',
                                    style: TextStyle(
                                        color: Colors.grey[600], fontSize: 12)),
                              ])),
                          Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('PKR ${i.subtotal}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                Text('P: PKR ${i.profit}',
                                    style: TextStyle(
                                        color: Colors.teal[700], fontSize: 11)),
                              ]),
                        ]))),
                    const Divider(height: 20),
                    if (s.discountAmount > 0)
                      _dr('Discount', '- PKR ${s.discountAmount}',
                          Colors.orange[700]!),
                    if (s.carriageCharge > 0)
                      _dr('Carriage', '+ PKR ${s.carriageCharge}',
                          Colors.blue[700]!),
                    _dr('Final Total', 'PKR ${s.finalTotal}', kGreen,
                        bold: true, sz: 17),
                    _dr('Total Profit', 'PKR ${s.profit}', Colors.teal[700]!),

                    const SizedBox(height: 24),

                    // ADDED: Reprint Receipt Button
                    SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.receipt_long,
                              color: Colors.white),
                          label: const Text('View / Reprint Receipt',
                              style: TextStyle(color: Colors.white)),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: kGreen,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: () {
                            Navigator.pop(context); // Close bottom sheet

                            // Map Sale items to the format ReceiptScreen expects
                            final cartItems = s.items
                                .map((i) => {
                                      'product': Product(
                                          id: i.productId,
                                          sku: '',
                                          name: i.productDesc.split('\n').first,
                                          size: '',
                                          thickness: '',
                                          itemType: '',
                                          category: '',
                                          price: i.unitPrice,
                                          costPrice: i.costPrice,
                                          quantity: 0,
                                          stockQty: 0),
                                      'qty': i.qty,
                                      'unit_price': i.unitPrice,
                                      'product_desc': i.productDesc,
                                    })
                                .toList();

                            final customer = s.customerName != null
                                ? Customer(
                                    id: s.customerId ?? 0,
                                    name: s.customerName!,
                                    phone: s.customerPhone,
                                    address: '',
                                    city: '',
                                    balance: 0,
                                    creditLimit: 0)
                                : null;

                            // Open Receipt Screen
                            Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => ReceiptScreen(
                                        saleId: s.id,
                                        cartItems: cartItems,
                                        grandTotal: s.finalTotal,
                                        discountAmount: s.discountAmount,
                                        carriageCharge: s.carriageCharge,
                                        customer: customer,
                                        paymentType: s.paymentType)));
                          },
                        ))
                  ]))));

  Widget _dr(String l, String v, Color c,
          {bool bold = false, double sz = 14}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 5),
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

  Widget _sc(String l, String v, IconData icon, MaterialColor c) => Expanded(
      child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 5,
                    offset: const Offset(0, 2))
              ]),
          child: Row(children: [
            Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                    color: c[50], borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, color: c[700], size: 20)),
            const SizedBox(width: 8),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(l,
                      style: TextStyle(color: Colors.grey[600], fontSize: 11)),
                  Text(v,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13),
                      overflow: TextOverflow.ellipsis),
                ])),
          ])));

  Widget _bar(String l, int v, int max, MaterialColor c) {
    final pct = max > 0 ? (v / max).clamp(0.0, 1.0) : 0.0;
    return Row(children: [
      SizedBox(width: 65, child: Text(l, style: const TextStyle(fontSize: 12))),
      Expanded(
          child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 14,
                  backgroundColor: c[50],
                  valueColor: AlwaysStoppedAnimation<Color>(c[600]!)))),
      const SizedBox(width: 8),
      SizedBox(
          width: 90,
          child: Text('PKR $v',
              textAlign: TextAlign.right,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.bold, color: c[700]))),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════════
// PROFIT & LOSS SCREEN
// ═══════════════════════════════════════════════════════════════
class ProfitLossScreen extends StatefulWidget {
  const ProfitLossScreen({super.key});
  @override
  State<ProfitLossScreen> createState() => _ProfitLossScreenState();
}

class _ProfitLossScreenState extends State<ProfitLossScreen> {
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _loading = false;
  int _revenue = 0, _cogs = 0, _expenses = 0;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse(
          '$kApiUrl/api/accounting/profit-loss?from_date=${_fmt(_from)}&to_date=${_fmt(_to)}'));
      if (res.statusCode == 200) {
        final data = json.decode(res.body)['data'] as List;
        
        int rev = 0;
        int cog = 0;
        int exp = 0;

        for (final row in data) {
          final code = row['account_code']?.toString() ?? '';
          final dr = (row['total_debit'] as num?)?.toInt() ?? 0;
          final cr = (row['total_credit'] as num?)?.toInt() ?? 0;

          if (code.startsWith('4')) {
            rev += (cr - dr);
          } else if (code == '5000') {
            cog += (dr - cr);
          } else if (code.startsWith('5')) {
            exp += (dr - cr);
          }
        }

        setState(() {
          _revenue = rev;
          _cogs = cog;
          _expenses = exp;
          _loading = false;
        });
      }
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  Future<void> _pickRange() async {
    final p = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime.now(),
        initialDateRange: DateTimeRange(start: _from, end: _to));
    if (p != null) {
      setState(() {
        _from = p.start;
        _to = p.end;
      });
      _fetch();
    }
  }

  int get _grossProfit => _revenue - _cogs;
  int get _netProfit => _grossProfit - _expenses;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Profit & Loss')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                GestureDetector(
                    onTap: _pickRange,
                    child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                            color: Colors.green[50],
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.green[200]!)),
                        child: Row(children: [
                          const Icon(Icons.date_range, color: kGreen),
                          const SizedBox(width: 8),
                          Text(
                              '${_from.day}/${_from.month}/${_from.year}  →  ${_to.day}/${_to.month}/${_to.year}',
                              style: const TextStyle(
                                  color: kGreen, fontWeight: FontWeight.w600)),
                          const Spacer(),
                          const Icon(Icons.edit, color: kGreen, size: 16),
                        ]))),
                const SizedBox(height: 20),
                Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 8,
                              offset: const Offset(0, 2))
                        ]),
                    child: Column(children: [
                      _plRow('Revenue (Sales)', _revenue, Colors.green),
                      _plRow('Less: Cost of Goods', -_cogs, Colors.orange),
                      const Divider(height: 20),
                      _plRow('Gross Profit', _grossProfit, Colors.teal,
                          bold: true),
                      _plRow('Less: Expenses', -_expenses, Colors.red),
                      const Divider(height: 20),
                      _plRow('NET PROFIT / LOSS', _netProfit,
                          _netProfit >= 0 ? Colors.green : Colors.red,
                          bold: true, sz: 18),
                    ])),
                const SizedBox(height: 16),
                Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      _plBar('Revenue', _revenue, _revenue, Colors.green),
                      const SizedBox(height: 8),
                      _plBar('COGS', _cogs, _revenue, Colors.orange),
                      const SizedBox(height: 8),
                      _plBar('Expenses', _expenses, _revenue, Colors.red),
                      const SizedBox(height: 8),
                      _plBar('Net Profit', _netProfit < 0 ? 0 : _netProfit,
                          _revenue, Colors.teal),
                    ])),
              ]),
      );

  Widget _plRow(String l, int v, Color c,
          {bool bold = false, double sz = 15}) =>
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(l,
                style: TextStyle(
                    fontSize: sz,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
            Text('PKR $v',
                style: TextStyle(
                    fontSize: sz,
                    color: c,
                    fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
          ]));

  Widget _plBar(String l, int v, int max, MaterialColor c) {
    final pct = max > 0 ? (v.abs() / max).clamp(0.0, 1.0) : 0.0;
    return Row(children: [
      SizedBox(width: 80, child: Text(l, style: const TextStyle(fontSize: 12))),
      Expanded(
          child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 14,
                  backgroundColor: c[50],
                  valueColor: AlwaysStoppedAnimation(c[600]!)))),
      const SizedBox(width: 8),
      SizedBox(
          width: 80,
          child: Text('PKR $v',
              textAlign: TextAlign.right,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.bold, color: c[700]))),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════════
// SETTINGS SCREEN
// ═══════════════════════════════════════════════════════════════
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _tile(Icons.store, 'Business Info', () {}),
          if (AppSession.canManageUsers)
            _tile(
                Icons.manage_accounts,
                'User Management',
                () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const UserManagementScreen()))),
          _tile(Icons.print, 'Printer Settings', () {}),
          _tile(Icons.backup, 'Backup / Restore', () {}),
          _tile(Icons.info_outline, 'About', () {}),
        ]),
      );

  Widget _tile(IconData icon, String label, VoidCallback onTap) => Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: Icon(icon, color: kGreen),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: onTap,
      ));
}

// ═══════════════════════════════════════════════════════════════
// BALANCE SHEET SCREEN
// ═══════════════════════════════════════════════════════════════
class BalanceSheetScreen extends StatefulWidget {
  const BalanceSheetScreen({super.key});
  @override
  State<BalanceSheetScreen> createState() => _BalanceSheetScreenState();
}

class _BalanceSheetScreenState extends State<BalanceSheetScreen> {
  DateTime _date = DateTime.now();
  bool _loading = false;
  List<Map<String, dynamic>> _data = [];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse(
          '$kApiUrl/api/accounting/balance-sheet?date=${_fmt(_date)}'));
      if (res.statusCode == 200) {
        setState(() {
          _data = (json.decode(res.body)['data'] as List)
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _loading = false;
        });
      }
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final assets = _data.where((e) => e['account_code'].toString().startsWith('1')).toList();
    final liabilities = _data.where((e) => e['account_code'].toString().startsWith('2')).toList();
    final equity = _data.where((e) => e['account_code'].toString().startsWith('3')).toList();

    int totalAssets = assets.fold(0, (s, e) => s + (e['balance'] as num).toInt());
    int totalLiab = liabilities.fold(0, (s, e) => s + (e['balance'] as num).toInt());
    int totalEq = equity.fold(0, (s, e) => s + (e['balance'] as num).toInt());

    return Scaffold(
      appBar: AppBar(title: const Text('Balance Sheet')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              _section('ASSETS', assets, totalAssets, Colors.green),
              const SizedBox(height: 20),
              _section('LIABILITIES', liabilities, -totalLiab, Colors.red),
              const SizedBox(height: 20),
              _section('EQUITY', equity, -totalEq, Colors.indigo),
              const Divider(height: 40),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Total Liabilities & Equity', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text('PKR ${-(totalLiab + totalEq)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
              ]),
              if (totalAssets != -(totalLiab + totalEq))
                 Padding(
                   padding: const EdgeInsets.only(top: 8),
                   child: Text('Warning: Balance Mismatch (PKR ${totalAssets + totalLiab + totalEq})', 
                        style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold)),
                 ),
            ]),
    );
  }

  Widget _section(String title, List<Map<String, dynamic>> items, int total, Color color) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 14)),
      const Divider(),
      ...items.map((e) {
        int val = (e['balance'] as num).toInt();
        if (title != 'ASSETS') val = -val;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(e['account_name'] ?? ''),
            Text('PKR $val'),
          ]),
        );
      }),
      const Divider(),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Total $title', style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('PKR $total', style: const TextStyle(fontWeight: FontWeight.bold)),
      ]),
    ]);
  }
}
