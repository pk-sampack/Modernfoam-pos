// lib/main.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'screens/shift_report.dart';
import 'utils.dart';
import 'screens/pos.dart';
import 'screens/inventory.dart';
import 'screens/purchase_orders.dart';
import 'screens/reports.dart';
import 'screens/customers.dart';
import 'screens/pending_returns.dart';
import 'screens/payment_voucher.dart';
import 'screens/accounting.dart';
import 'screens/transfer_money.dart';
import 'screens/expenses.dart'; // 🟢 Added Expenses Import!
import 'screens/warehouses.dart';

void main() async {
  // Required so we can use async before runApp
  WidgetsFlutterBinding.ensureInitialized(); 
  
  // Load the saved session from phone storage
  await AppSession.init();                   
  
  runApp(const ModernFoamPOS());
}

class ModernFoamPOS extends StatelessWidget {
  const ModernFoamPOS({super.key});
  
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Modern Foam POS',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: kGreen),
      useMaterial3: true,
      appBarTheme: const AppBarTheme(
        backgroundColor: kGreen,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
    ),
    // Skip login screen if user is already logged in
    initialRoute: AppSession.userId != 0 ? '/dashboard' : '/login',
    routes: {
      '/login':     (_) => const LoginScreen(),
      '/dashboard': (_) => const DashboardScreen(),
    },
  );
}

// ═══════════════════════════════════════════════════════════════
// LOGIN SCREEN
// ═══════════════════════════════════════════════════════════════
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override State<LoginScreen> createState() => _LoginScreenState();
}
class _LoginScreenState extends State<LoginScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure  = true;
  bool _loading  = false;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_userCtrl.text.isEmpty || _passCtrl.text.isEmpty) {
      showSnack(context, 'Please enter credentials.', color: Colors.red); return;
    }
    setState(() => _loading = true);
    
    try {
      final res = await http.post(Uri.parse('$kApiUrl/api/users/login'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'username': _userCtrl.text.trim(),
            'password': _passCtrl.text,
          }));
          
      if (res.statusCode == 200) {
        final d = json.decode(res.body);
        
        // Save to persistent storage
        await AppSession.save(
          d['id'] ?? 1, 
          d['username'] ?? _userCtrl.text.trim(), 
          d['name'] ?? _userCtrl.text.trim(), 
          d['role'] ?? 'cashier'
        );
        
        if (mounted) Navigator.pushReplacementNamed(context, '/dashboard');
        return;
      }
    } catch (e) {
      debugPrint('API Login error: $e'); 
    }

    if (mounted) showSnack(context, 'Invalid credentials.', color: Colors.red);
    
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: kLight,
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: kGreen, borderRadius: BorderRadius.circular(24)),
          child: const Icon(Icons.storefront, size: 60, color: Colors.white),
        ),
        const SizedBox(height: 20),
        const Text('Modern Foam Center',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: kGreen)),
        const Text('Point of Sale System', style: TextStyle(color: Colors.grey, fontSize: 14)),
        const SizedBox(height: 40),
        TextField(controller: _userCtrl,
            decoration: kField('Username', icon: Icons.person),
            onSubmitted: (_) => _login()),
        const SizedBox(height: 14),
        TextField(
          controller: _passCtrl, obscureText: _obscure,
          decoration: kField('Password', icon: Icons.lock).copyWith(
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _obscure = !_obscure))),
          onSubmitted: (_) => _login(),
        ),
        const SizedBox(height: 24),
        _loading
            ? const CircularProgressIndicator()
            : greenBtn('LOGIN', _login, icon: Icons.login),
      ]),
    ))),
  );
}

// ═══════════════════════════════════════════════════════════════
// DASHBOARD SCREEN (WIRED TO ERP GL)
// ═══════════════════════════════════════════════════════════════
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override State<DashboardScreen> createState() => _DashboardScreenState();
}
class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic> _stats = {};
  bool _loading = true;

  @override void initState() { super.initState(); _loadStats(); }

  Future<void> _loadStats() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/dashboard'));
      if (res.statusCode == 200 && mounted) {
        setState(() { 
          _stats = json.decode(res.body); 
          _loading = false; 
        });
      }
    } catch (_) { 
      if (mounted) setState(() => _loading = false); 
    }
  }

  @override
  Widget build(BuildContext context) {
    // 🟢 Expenses added here!
    final allTiles = [
      {'icon': Icons.shopping_cart, 'label': 'POS', 'color': Colors.green, 'route': const POSScreen(), 'always': true},
      {'icon': Icons.people, 'label': 'Customers', 'color': Colors.indigo, 'route': const CustomerListScreen(), 'always': true},
      {'icon': Icons.money_off, 'label': 'Expenses', 'color': Colors.red, 'route': const ExpensesScreen(), 'always': true},
      {'icon': Icons.receipt_long, 'label': 'Payment Voucher', 'color': Colors.deepPurple, 'route': const PaymentVoucherScreen(), 'always': true},
      {'icon': Icons.inventory_2, 'label': 'Inventory', 'color': Colors.blue, 'route': const InventoryScreen(), 'always': false},
      {'icon': Icons.warehouse, 'label': 'Warehouses', 'color': Colors.indigo, 'route': const WarehousesScreen(), 'always': false},
      {'icon': Icons.receipt, 'label': 'Purchase Orders', 'color': Colors.orange, 'route': const PurchaseOrdersScreen(), 'always': false},
      {'icon': Icons.account_balance, 'label': 'ERP & Accounts', 'color': Colors.brown, 'route': const AccountingHubScreen(), 'always': false},
      {'icon': Icons.bar_chart, 'label': 'Reports', 'color': Colors.teal, 'route': const ReportsMenuScreen(), 'always': false},
      {'icon': Icons.pending_actions, 'label': 'Pending Returns', 'color': Colors.amber, 'route': const PendingReturnsScreen(), 'always': false},
      {'icon': Icons.settings, 'label': 'Settings', 'color': Colors.blueGrey, 'route': const SettingsScreen(), 'always': false},
      {'icon': Icons.lock_clock, 'label': 'Day Close', 'color': Colors.deepOrange, 'route': const ShiftReportScreen(), 'always': true},
      {'icon': Icons.swap_horiz, 'label': 'Transfer', 'color': Colors.blueGrey, 'route': const TransferMoneyScreen(), 'always': true},
    ];

    final tiles = allTiles.where((t) {
      if (t['always'] == true) return true;
      if (t['label'] == 'Pending Returns') return AppSession.isManager;
      if (t['label'] == 'Settings') return AppSession.isAdmin;
      return AppSession.isManager;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Modern Foam Center'),
          Text('${AppSession.name}  ·  ${AppSession.roleLabel}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.normal, color: Colors.white70)),
        ]),
        actions: [
          IconButton(icon: const Icon(Icons.refresh, color: Colors.white), onPressed: _loadStats),
          IconButton(icon: const Icon(Icons.logout, color: Colors.white),
              onPressed: () async {
                await AppSession.clear(); 
                if (context.mounted) {
                  Navigator.pushReplacementNamed(context, '/login');
                }
              }),
        ],
      ),
      backgroundColor: Colors.grey[100],
      body: RefreshIndicator(
        onRefresh: _loadStats,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (!_loading) ...[
            // 🟢 ERP ROW 1: Revenue vs Profit
            Row(children: [
              _statCard('Today\'s Revenue', 'PKR ${_stats['today_sales'] ?? 0}', Icons.trending_up, Colors.green),
              const SizedBox(width: 10),
              _statCard('Today\'s Profit', 'PKR ${_stats['today_profit'] ?? 0}', Icons.account_balance_wallet, Colors.teal),
            ]),
            const SizedBox(height: 10),
            
            // 🟢 ERP ROW 2: The Vault
            Row(children: [
              _statCard('Cash in Hand', 'PKR ${_stats['total_cash'] ?? 0}', Icons.payments, Colors.blue),
              const SizedBox(width: 10),
              _statCard('Receivables', 'PKR ${_stats['total_receivable'] ?? 0}', Icons.handshake, Colors.purple),
            ]),
            const SizedBox(height: 10),
            
            // 🟢 ROW 3: Alerts
            Row(children: [
              _statCard('Low Stock', '${_stats['low_stock_count'] ?? 0} items', Icons.warning_amber, Colors.orange),
              const SizedBox(width: 10),
              _statCard('Payables (AP)', 'PKR ${_stats['total_payable'] ?? 0}', Icons.outbox, Colors.red),
            ]),

            if (_stats['pending_returns'] != null && _stats['pending_returns'] > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  const Icon(Icons.pending_actions, color: Color(0xFFFF8F00)),
                  const SizedBox(width: 10),
                  Text('${_stats['pending_returns']} return(s) pending approval',
                      style: const TextStyle(color: Color(0xFFE65100), fontWeight: FontWeight.bold)),
                ]),
              ),
            ],
            const SizedBox(height: 20),
          ] else
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
          GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, crossAxisSpacing: 14, mainAxisSpacing: 14, childAspectRatio: 1.3),
            itemCount: tiles.length,
            itemBuilder: (_, i) {
              final t = tiles[i];
              final color = t['color'] as MaterialColor;
              return InkWell(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => t['route'] as Widget)),
                child: Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 3))]),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: color.shade50, borderRadius: BorderRadius.circular(14)),
                      child: Icon(t['icon'] as IconData, size: 34, color: color.shade700)),
                    const SizedBox(height: 10),
                    Text(t['label'] as String, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14), textAlign: TextAlign.center),
                  ]),
                ),
              );
            },
          ),
        ]),
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, MaterialColor color) =>
      Expanded(child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2))]),
        child: Row(children: [
          Container(padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.shade50, borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, color: color.shade700, size: 22)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: Colors.grey[600], fontSize: 11)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
          ])),
        ]),
      ));
}
