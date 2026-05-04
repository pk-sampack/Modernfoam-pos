// lib/utils.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart'; // REQUIRED FOR PERSISTENT LOGIN

import 'models.dart';

const String kApiUrl      = 'https://pos.mirzadigital.co.uk';
const Color  kGreen       = Color(0xFF2E7D32);
const Color  kLight       = Color(0xFFF1F8E9);
const String kManagerPass = 'manager123';

class AppSession {
  static int    userId   = 0; // Default to 0 to track logged-out state
  static String username = '';
  static String name     = '';
  static String role     = 'cashier';

  static bool get isAdmin    => role == 'admin';
  static bool get isManager  => role == 'admin' || role == 'manager';
  static bool get isCashier  => true;

  static bool get canManageUsers   => isAdmin;
  static bool get canViewReports   => isManager;
  static bool get canEditInventory => isManager;
  static bool get canManagePO      => isManager;
  static bool get canGiveDiscount  => isManager;
  static bool get canViewAccounts  => isManager;
  static bool get canApproveReturns => isManager;
  static bool get canViewCustomers => isCashier;

  static String get roleLabel {
    switch (role) {
      case 'admin':   return 'Administrator';
      case 'manager': return 'Manager';
      default:        return 'Cashier';
    }
  }

  static Color get roleColor {
    switch (role) {
      case 'admin':   return Colors.red;
      case 'manager': return Colors.orange;
      default:        return Colors.blue;
    }
  }

  // --- NEW: Load saved session when app starts ---
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    userId   = prefs.getInt('userId') ?? 0;
    username = prefs.getString('username') ?? '';
    name     = prefs.getString('name') ?? '';
    role     = prefs.getString('role') ?? 'cashier';
  }

  // --- NEW: Save session upon login ---
  static Future<void> save(int id, String u, String n, String r) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('userId', id);
    await prefs.setString('username', u);
    await prefs.setString('name', n);
    await prefs.setString('role', r);
    userId = id; username = u; name = n; role = r;
  }

  // --- UPDATED: Clear session upon logout ---
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear(); // Wipes data from phone storage
    userId = 0; username = ''; name = ''; role = 'cashier';
  }
}

void showSnack(BuildContext ctx, String msg, {Color color = kGreen}) =>
    ScaffoldMessenger.of(ctx).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );

Widget sectionTitle(String t) => Padding(
  padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
  child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
);

Widget greenBtn(String label, VoidCallback? onTap, {IconData? icon, Color? color}) =>
    SizedBox(width: double.infinity,
      child: ElevatedButton.icon(
        icon:  Icon(icon ?? Icons.check, color: Colors.white),
        label: Text(label, style: const TextStyle(color: Colors.white, fontSize: 16)),
        style: ElevatedButton.styleFrom(
          backgroundColor: color ?? kGreen,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: onTap,
      ));

InputDecoration kField(String hint, {IconData? icon}) => InputDecoration(
  hintText: hint,
  prefixIcon: icon != null ? Icon(icon, color: kGreen) : null,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
);

Future<bool> requireManagerAuth(BuildContext context) async {
  if (AppSession.isManager) return true;
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Row(children: [
        Icon(Icons.lock, color: kGreen), SizedBox(width: 8),
        Text('Manager Access'),
      ]),
      content: TextField(
        controller: ctrl,
        obscureText: true,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: kField('Manager PIN', icon: Icons.key),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: kGreen),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Confirm', style: TextStyle(color: Colors.white))),
      ],
    ));
  if (ok != true) return false;
  if (ctrl.text == kManagerPass) return true;
  if (context.mounted) showSnack(context, 'Wrong PIN.', color: Colors.red);
  return false;
}

Future<Customer?> showCustomerPicker(BuildContext context) async {
  return await showModalBottomSheet<Customer>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (_, ctrl) => _CustomerPickerSheet(scrollController: ctrl),
    ),
  );
}

class _CustomerPickerSheet extends StatefulWidget {
  final ScrollController scrollController; 
  const _CustomerPickerSheet({required this.scrollController}); 
  
  @override State<_CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends State<_CustomerPickerSheet> {
  String _q = '';
  List<Customer> _customers = [];
  bool _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/customers'));
      if (res.statusCode == 200) {
        setState(() {
          _customers = (json.decode(res.body)['data'] as List)
              .map((j) => Customer.fromJson(j)).toList();
          _loading = false;
        });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  List<Customer> get _filtered => _customers.where((c) {
    final lq = _q.toLowerCase();
    return c.name.toLowerCase().contains(lq) || c.phone.contains(lq);
  }).toList();

  @override
  Widget build(BuildContext context) => Column(children: [
    Container(margin: const EdgeInsets.only(top: 12), width: 40, height: 4,
        decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2))),
    Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: TextField(
        autofocus: true,
        onChanged: (v) => setState(() => _q = v),
        decoration: kField('🔍 Search customer...').copyWith(
          filled: true, fillColor: Colors.grey[100],
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
      )),
    Expanded(child: _loading
    ? const Center(child: CircularProgressIndicator())
    : _filtered.isEmpty
        ? Center(child: Text('No customers found.', style: TextStyle(color: Colors.grey[500])))
        : ListView.builder(
            controller: widget.scrollController,
            itemCount: _filtered.length,
            itemBuilder: (_, i) {
                  final c = _filtered[i];
                  return ListTile(
                    leading: CircleAvatar(backgroundColor: Colors.indigo[50],
                      child: Text(c.name.isNotEmpty ? c.name[0].toUpperCase() : '?', style: TextStyle(color: Colors.indigo[700], fontWeight: FontWeight.bold))),
                    title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(c.phone),
                    trailing: c.balance > 0 ? Text('Owes: PKR ${c.balance}', style: TextStyle(color: Colors.red[700], fontSize: 11)) : null,
                    onTap: () => Navigator.pop(context, c),
                  );
                })),
  ]);
}