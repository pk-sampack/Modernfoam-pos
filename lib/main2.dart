import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

// Import our custom modules
import 'utils.dart';
import 'screens/pos.dart';
import 'screens/inventory.dart';
import 'screens/purchase_orders.dart';
import 'screens/reports.dart';

void main() {
  runApp(const ModernFoamPOS());
}

class ModernFoamPOS extends StatelessWidget {
  const ModernFoamPOS({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Modern Foam POS',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32)),
      useMaterial3: true,
      appBarTheme: const AppBarTheme(
        backgroundColor: kGreen,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
    ),
    initialRoute: '/login',
    routes: {
      '/login':     (_) => const LoginScreen(),
      '/dashboard': (_) => const DashboardScreen(),
    },
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override State<LoginScreen> createState() => _LoginScreenState();
}
class _LoginScreenState extends State<LoginScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool  _obscure  = true;

  void _login() {
    if (_userCtrl.text.isEmpty || _passCtrl.text.isEmpty) {
      showSnack(context, 'Please enter credentials.', color: Colors.red); return;
    }
    if (_userCtrl.text == 'admin' && _passCtrl.text == 'admin123') {
      Navigator.pushReplacementNamed(context, '/dashboard');
    } else {
      showSnack(context, 'Invalid credentials.', color: Colors.red);
    }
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
            decoration: kField('Username or Phone', icon: Icons.person)),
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
        greenBtn('LOGIN', _login, icon: Icons.login),
        const SizedBox(height: 16),
        TextButton(onPressed: () {},
            child: const Text('Forgot Password?', style: TextStyle(color: kGreen))),
      ]),
    ))),
  );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override State<DashboardScreen> createState() => _DashboardScreenState();
}
class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic> _stats = {};
  bool _loading = true;

  @override void initState() { super.initState(); _loadStats(); }

  Future<void> _loadStats() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/dashboard'));
      if (res.statusCode == 200) {
        setState(() { _stats = json.decode(res.body); _loading = false; });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) {
    final tiles = [
      {'icon': Icons.shopping_cart,   'label': 'POS',             'color': Colors.green,  'route': const POSScreen()},
      {'icon': Icons.inventory_2,     'label': 'Inventory',       'color': Colors.blue,   'route': const InventoryScreen()},
      {'icon': Icons.receipt_long,    'label': 'Purchase Orders','color': Colors.orange, 'route': const PurchaseOrdersScreen()},
      {'icon': Icons.account_balance, 'label': 'Accounts',       'color': Colors.purple, 'route': const AccountsScreen()},
      {'icon': Icons.bar_chart,       'label': 'Reports',        'color': Colors.teal,   'route': const ReportsMenuScreen()},
      {'icon': Icons.settings,        'label': 'Settings',       'color': Colors.grey,   'route': const SettingsScreen()},
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Modern Foam Center'), actions: [
        IconButton(icon: const Icon(Icons.refresh, color: Colors.white), onPressed: _loadStats),
        IconButton(icon: const Icon(Icons.logout, color: Colors.white),
            onPressed: () => Navigator.pushReplacementNamed(context, '/login')),
      ]),
      backgroundColor: Colors.grey[100],
      body: RefreshIndicator(
        onRefresh: _loadStats,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (!_loading) ...[
            Row(children: [
              _statCard('Today Sales',  'PKR ${_stats['today_sales']  ?? 0}', Icons.today,          Colors.green),
              const SizedBox(width: 10),
              _statCard('Month Sales',  'PKR ${_stats['month_sales']  ?? 0}', Icons.calendar_month,  Colors.blue),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              _statCard('Low Stock',   '${_stats['low_stock_count']   ?? 0} items', Icons.warning_amber,  Colors.orange),
              const SizedBox(width: 10),
              _statCard('Pending POs', '${_stats['pending_pos']        ?? 0}',       Icons.pending_actions, Colors.purple),
            ]),
            const SizedBox(height: 20),
          ] else
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
          GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, crossAxisSpacing: 14, mainAxisSpacing: 14, childAspectRatio: 1.3),
            itemCount: tiles.length,
            itemBuilder: (_, i) {
              final t = tiles[i]; final color = t['color'] as MaterialColor;
              return InkWell(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => t['route'] as Widget)),
                child: Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 8, offset: const Offset(0, 3))]),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: color[50], borderRadius: BorderRadius.circular(14)),
                      child: Icon(t['icon'] as IconData, size: 34, color: color[700])),
                    const SizedBox(height: 10),
                    Text(t['label'] as String,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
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
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6, offset: const Offset(0, 2))]),
        child: Row(children: [
          Container(padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color[50], borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, color: color[700], size: 22)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: Colors.grey[600], fontSize: 11)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                overflow: TextOverflow.ellipsis),
          ])),
        ]),
      ));
}