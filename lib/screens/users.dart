// lib/screens/users.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import '../models.dart';
import '../utils.dart';

// ═══════════════════════════════════════════════════════════════
// USER MANAGEMENT SCREEN
// ═══════════════════════════════════════════════════════════════
class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key});
  @override State<UserManagementScreen> createState() => _UserManagementScreenState();
}
class _UserManagementScreenState extends State<UserManagementScreen> {
  List<AppUser> _users   = [];
  bool          _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/users'));
      if (res.statusCode == 200) {
        setState(() {
          _users   = (json.decode(res.body)['data'] as List).map((j) => AppUser.fromJson(j)).toList();
          _loading = false;
        });
      }
    } catch (_) { setState(() => _loading = false); }
  }

  Future<void> _toggleActive(AppUser u) async {
    final res = await http.put(Uri.parse('$kApiUrl/api/users/${u.id}'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'is_active': !u.isActive}));
    if (res.statusCode == 200) {
      _fetch();
    } else if (mounted) {
      showSnack(context, 'Failed to update.', color: Colors.red);
    }
  }

  Future<void> _delete(AppUser u) async {
    if (u.id == AppSession.userId) {
      showSnack(context, 'Cannot delete your own account.', color: Colors.red);
      return;
    }
    final ok = await showDialog<bool>(context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete User'),
        content: Text('Delete "${u.name}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ]));
    if (ok != true) return;
    final res = await http.delete(Uri.parse('$kApiUrl/api/users/${u.id}'));
    if (res.statusCode == 200 && mounted) {
      showSnack(context, 'User deleted.');
      _fetch();
    }
  }

  Color _roleColor(String r) => r == 'admin' ? Colors.red : r == 'manager' ? Colors.orange : Colors.blue;
  IconData _roleIcon(String r) => r == 'admin' ? Icons.admin_panel_settings : r == 'manager' ? Icons.manage_accounts : Icons.point_of_sale;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('User Management')),
    floatingActionButton: AppSession.canManageUsers
        ? FloatingActionButton.extended(
            backgroundColor: kGreen,
            icon: const Icon(Icons.person_add, color: Colors.white),
            label: const Text('Add User', style: TextStyle(color: Colors.white)),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const AddEditUserScreen()));
              _fetch();
            })
        : null,
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(children: [
            Container(color: Colors.white, padding: const EdgeInsets.all(12),
              child: Row(children: [
                _legend('Admin', Colors.red), const SizedBox(width: 16),
                _legend('Manager', Colors.orange), const SizedBox(width: 16),
                _legend('Cashier', Colors.blue), const Spacer(),
                Text('${_users.length} users', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
              ]),
            ),
            const Divider(height: 1),
            Expanded(child: RefreshIndicator(
              onRefresh: _fetch,
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: _users.length,
                itemBuilder: (_, i) {
                  final u = _users[i];
                  final rc = _roleColor(u.role);
                  final isMe = u.id == AppSession.userId;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        CircleAvatar(backgroundColor: rc.withValues(alpha: 0.12), radius: 26,
                          child: Icon(_roleIcon(u.role), color: rc, size: 26)),
                        const SizedBox(width: 14),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Text(u.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                            if (isMe) ...[
                              const SizedBox(width: 6),
                              Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(color: Colors.green[50], borderRadius: BorderRadius.circular(4)),
                                child: const Text('You', style: TextStyle(fontSize: 10, color: kGreen, fontWeight: FontWeight.bold))),
                            ],
                          ]),
                          Text('@${u.username}', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                          const SizedBox(height: 4),
                          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: rc.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
                            child: Text(u.roleLabel, style: TextStyle(color: rc, fontSize: 11, fontWeight: FontWeight.bold))),
                        ])),
                        if (AppSession.canManageUsers && !isMe) ...[
                          Switch(value: u.isActive, activeThumbColor: kGreen, onChanged: (_) => _toggleActive(u)),
                          IconButton(icon: const Icon(Icons.edit, color: Colors.blue, size: 20),
                            onPressed: () async {
                              await Navigator.push(context, MaterialPageRoute(builder: (_) => AddEditUserScreen(user: u)));
                              _fetch();
                            }),
                          IconButton(icon: const Icon(Icons.delete, color: Colors.red, size: 20), onPressed: () => _delete(u)),
                        ] else if (!AppSession.canManageUsers)
                          Icon(u.isActive ? Icons.check_circle : Icons.cancel, color: u.isActive ? Colors.green : Colors.grey),
                      ]),
                    ),
                  );
                }),
            )),
          ]),
  );

  Widget _legend(String label, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
    const SizedBox(width: 4),
    Text(label, style: TextStyle(color: Colors.grey[700], fontSize: 11)),
  ]);
}

// ═══════════════════════════════════════════════════════════════
// ADD / EDIT USER SCREEN
// ═══════════════════════════════════════════════════════════════
class AddEditUserScreen extends StatefulWidget {
  final AppUser? user;
  const AddEditUserScreen({super.key, this.user});
  @override State<AddEditUserScreen> createState() => _AddEditUserScreenState();
}
class _AddEditUserScreenState extends State<AddEditUserScreen> {
  final _nameCtrl  = TextEditingController();
  final _userCtrl  = TextEditingController();
  final _passCtrl  = TextEditingController();
  final _pass2Ctrl = TextEditingController();
  String _role     = 'cashier';
  bool   _active   = true;
  bool   _obscure  = true;
  bool   _saving   = false;

  static const _roleInfo = {
    'admin':   {'label': 'Administrator', 'desc': 'Full access: users, inventory, POs, reports, accounts, customers', 'icon': Icons.admin_panel_settings, 'color': Colors.red},
    'manager': {'label': 'Manager', 'desc': 'Inventory, POs, reports, accounts, customers. No user management.', 'icon': Icons.manage_accounts, 'color': Colors.orange},
    'cashier': {'label': 'Cashier', 'desc': 'POS and customer lookup only. No reports or inventory editing.', 'icon': Icons.point_of_sale, 'color': Colors.blue},
  };

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    if (u != null) {
      _nameCtrl.text = u.name;
      _userCtrl.text = u.username;
      _role          = u.role;
      _active        = u.isActive;
    }
  }

  Future<void> _save() async {
    if (_nameCtrl.text.isEmpty || _userCtrl.text.isEmpty) {
      showSnack(context, 'Name and username are required.', color: Colors.red); return;
    }
    if (widget.user == null && _passCtrl.text.isEmpty) {
      showSnack(context, 'Password is required for new users.', color: Colors.red); return;
    }
    if (_passCtrl.text.isNotEmpty && _passCtrl.text != _pass2Ctrl.text) {
      showSnack(context, 'Passwords do not match.', color: Colors.red); return;
    }

    setState(() => _saving = true);
    final body = <String, dynamic>{
      'name':      _nameCtrl.text.trim(),
      'username':  _userCtrl.text.trim(),
      'role':      _role,
      'is_active': _active,
    };
    if (_passCtrl.text.isNotEmpty) body['password'] = _passCtrl.text;

    try {
      final res = widget.user == null
          ? await http.post(Uri.parse('$kApiUrl/api/users'), headers: {'Content-Type': 'application/json'}, body: json.encode(body))
          : await http.put(Uri.parse('$kApiUrl/api/users/${widget.user!.id}'), headers: {'Content-Type': 'application/json'}, body: json.encode(body));
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Saved!');
        Navigator.pop(context);
      } else {
        throw Exception(json.decode(res.body)['detail'] ?? res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.user == null ? 'Add User' : 'Edit User')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        sectionTitle('User Details'),
        TextField(controller: _nameCtrl, decoration: kField('Full Name', icon: Icons.badge)),
        const SizedBox(height: 12),
        TextField(controller: _userCtrl, decoration: kField('Username (for login)', icon: Icons.person), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_]'))]),
        const SizedBox(height: 12),
        sectionTitle(widget.user == null ? 'Password' : 'Change Password (leave blank to keep)'),
        TextField(controller: _passCtrl, obscureText: _obscure,
          decoration: kField('Password', icon: Icons.lock).copyWith(
            suffixIcon: IconButton(icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _obscure = !_obscure)))),
        const SizedBox(height: 12),
        TextField(controller: _pass2Ctrl, obscureText: _obscure, decoration: kField('Confirm Password', icon: Icons.lock_outline)),
        const SizedBox(height: 20),
        sectionTitle('Role'),
        ..._roleInfo.entries.map((e) {
          final key = e.key; final info = e.value; final sel = _role == key; final color = info['color'] as MaterialColor;
          return GestureDetector(
            onTap: () => setState(() => _role = key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: sel ? color[50] : Colors.white, borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: sel ? color : Colors.grey[300]!, width: sel ? 2 : 1)),
              child: Row(children: [
                Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: sel ? color[100] : Colors.grey[100], borderRadius: BorderRadius.circular(8)),
                  child: Icon(info['icon'] as IconData, color: sel ? color[700] : Colors.grey[500], size: 22)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(info['label'] as String, style: TextStyle(fontWeight: FontWeight.bold, color: sel ? color[800] : Colors.black87)),
                  const SizedBox(height: 2),
                  Text(info['desc'] as String, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                ])),
                if (sel) Icon(Icons.check_circle, color: color[700]),
              ]),
            ),
          );
        }),
        const SizedBox(height: 12),
        if (widget.user != null) ...[
          Card(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: SwitchListTile(
              title: const Text('Account Active', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(_active ? 'User can log in' : 'Login disabled for this user'),
              value: _active, activeThumbColor: kGreen, onChanged: (v) => setState(() => _active = v),
            )),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 12),
        _saving ? const Center(child: CircularProgressIndicator()) : greenBtn('Save User', _save, icon: Icons.save),
      ]),
    ),
  );
}
