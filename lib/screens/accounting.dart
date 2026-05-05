// lib/screens/accounting.dart
import 'trial_balance.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../../utils.dart';
import 'vendors.dart';
import 'journal.dart';
import 'profit_loss.dart';
class AccountingHubScreen extends StatelessWidget {
  const AccountingHubScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Accounting & ERP')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      _tile(context, Icons.account_tree, 'Chart of Accounts', Colors.indigo, const ChartOfAccountsScreen()),
      _tile(context, Icons.account_balance, 'Bank Accounts', Colors.teal, const BankAccountsScreen()),
      const SizedBox(height: 20),
      const Text('Coming in Phase 2 & 3:', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
      _tile(context, Icons.storefront, 'Vendor Ledger (AP)', Colors.red, const VendorsScreen()),
      _tile(context, Icons.import_contacts, 'Journal Entries', Colors.deepPurple, const JournalEntriesScreen()),
      _lockedTile(Icons.import_contacts, 'Journal Entries'),
      _tile(context, Icons.receipt_long, 'Trial Balance', Colors.blueGrey, const TrialBalanceScreen()),
      _tile(context, Icons.trending_up, 'Profit & Loss', Colors.teal, const ProfitLossScreen()),
    ]),
  );

  Widget _tile(BuildContext ctx, IconData icon, String label, MaterialColor color, Widget screen) =>
      Card(margin: const EdgeInsets.only(bottom: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ListTile(
          leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: color[50], borderRadius: BorderRadius.circular(8)), child: Icon(icon, color: color[700])),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
          trailing: const Icon(Icons.arrow_forward_ios, size: 16),
          onTap: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => screen)),
        ));

  Widget _lockedTile(IconData icon, String label) =>
      ListTile(leading: Icon(icon, color: Colors.grey), title: Text(label, style: const TextStyle(color: Colors.grey)), trailing: const Icon(Icons.lock, color: Colors.grey, size: 16));
}

// ═══════════════════════════════════════════════════════════════
// CHART OF ACCOUNTS SCREEN
// ═══════════════════════════════════════════════════════════════
class ChartOfAccountsScreen extends StatefulWidget {
  const ChartOfAccountsScreen({super.key});
  @override State<ChartOfAccountsScreen> createState() => _ChartOfAccountsScreenState();
}
class _ChartOfAccountsScreenState extends State<ChartOfAccountsScreen> {
  List<dynamic> _accounts = [];
  bool _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/accounting/coa'));
      if (res.statusCode == 200) setState(() => _accounts = json.decode(res.body)['data']);
    } catch (_) {} finally { setState(() => _loading = false); }
  }

  void _addAccount() {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    String type = 'Asset';

    showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('New Account', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        TextField(controller: codeCtrl, decoration: kField('Account Code (e.g. 1001)')),
        const SizedBox(height: 10),
        TextField(controller: nameCtrl, decoration: kField('Account Name (e.g. Cash in Hand)')),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: type, decoration: kField('Account Type'),
          items: ['Asset', 'Liability', 'Equity', 'Revenue', 'Expense'].map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
          onChanged: (v) => setS(() => type = v!),
        ),
        const SizedBox(height: 16),
        greenBtn('Save Account', () async {
          await http.post(Uri.parse('$kApiUrl/api/accounting/coa'), headers: {'Content-Type': 'application/json'},
              body: json.encode({'account_code': codeCtrl.text, 'account_name': nameCtrl.text, 'account_type': type}));
          if (ctx.mounted) { Navigator.pop(ctx); _fetch(); }
        })
      ]),
    )));
  }

  Color _typeColor(String type) {
    switch(type) {
      case 'Asset': return Colors.green; case 'Liability': return Colors.red; case 'Equity': return Colors.purple;
      case 'Revenue': return Colors.blue; case 'Expense': return Colors.orange; default: return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Chart of Accounts')),
    floatingActionButton: FloatingActionButton(onPressed: _addAccount, backgroundColor: kGreen, child: const Icon(Icons.add, color: Colors.white)),
    body: _loading ? const Center(child: CircularProgressIndicator()) : ListView.builder(
      padding: const EdgeInsets.all(12), itemCount: _accounts.length,
      itemBuilder: (_, i) {
        final a = _accounts[i];
        return Card(child: ListTile(
          leading: CircleAvatar(backgroundColor: _typeColor(a['account_type']).withValues(alpha: 0.1), child: Text(a['account_type'][0], style: TextStyle(color: _typeColor(a['account_type']), fontWeight: FontWeight.bold))),
          title: Text('${a['account_code']} - ${a['account_name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(a['account_type']),
        ));
      },
    ),
  );
}

// ═══════════════════════════════════════════════════════════════
// BANK ACCOUNTS SCREEN
// ═══════════════════════════════════════════════════════════════
class BankAccountsScreen extends StatefulWidget {
  const BankAccountsScreen({super.key});
  @override State<BankAccountsScreen> createState() => _BankAccountsScreenState();
}
class _BankAccountsScreenState extends State<BankAccountsScreen> {
  List<dynamic> _banks = [];
  bool _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/accounting/banks'));
      if (res.statusCode == 200) setState(() => _banks = json.decode(res.body)['data']);
    } catch (_) {} finally { setState(() => _loading = false); }
  }

  void _addBank() {
    final codeCtrl = TextEditingController(); final nameCtrl = TextEditingController(); final balCtrl = TextEditingController(text: '0');
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Add Bank Account', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        TextField(controller: codeCtrl, decoration: kField('GL Account Code (e.g. 1002)')),
        const SizedBox(height: 10),
        TextField(controller: nameCtrl, decoration: kField('Bank Name')),
        const SizedBox(height: 10),
        TextField(controller: balCtrl, keyboardType: TextInputType.number, decoration: kField('Opening Balance (PKR)')),
        const SizedBox(height: 16),
        greenBtn('Save Bank', () async {
          await http.post(Uri.parse('$kApiUrl/api/accounting/banks'), headers: {'Content-Type': 'application/json'},
              body: json.encode({'account_code': codeCtrl.text, 'bank_name': nameCtrl.text, 'opening_balance': int.tryParse(balCtrl.text) ?? 0}));
          if (ctx.mounted) { Navigator.pop(ctx); _fetch(); }
        })
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bank Accounts')),
    floatingActionButton: FloatingActionButton(onPressed: _addBank, backgroundColor: kGreen, child: const Icon(Icons.add, color: Colors.white)),
    body: _loading ? const Center(child: CircularProgressIndicator()) : ListView.builder(
      padding: const EdgeInsets.all(12), itemCount: _banks.length,
      itemBuilder: (_, i) {
        final b = _banks[i];
        return Card(child: ListTile(
          leading: const CircleAvatar(backgroundColor: Colors.teal, child: Icon(Icons.account_balance, color: Colors.white)),
          title: Text(b['bank_name'], style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('GL Code: ${b['account_code']}'),
          trailing: Text('PKR ${b['current_balance']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.green)),
        ));
      },
    ),
  );
}