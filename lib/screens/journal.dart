// lib/screens/journal.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils.dart';

class JournalEntriesScreen extends StatefulWidget {
  const JournalEntriesScreen({super.key});
  @override State<JournalEntriesScreen> createState() => _JournalEntriesScreenState();
}

class _JournalEntriesScreenState extends State<JournalEntriesScreen> {
  List<dynamic> _journals = [];
  bool _loading = true;
  String _errorMessage = '';

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    setState(() { _loading = true; _errorMessage = ''; });
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/accounting/journals'));
      if (res.statusCode == 200) {
        if (mounted) setState(() => _journals = json.decode(res.body)['data']);
      } else {
        // If the database fails, catch the text and show it on screen!
        if (mounted) setState(() => _errorMessage = 'Backend Error: ${res.body}');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'App Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    
    // Show the exact error if one occurred
    if (_errorMessage.isNotEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Journal Entries')),
        body: Center(child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(_errorMessage, style: const TextStyle(color: Colors.red, fontSize: 16, fontWeight: FontWeight.bold)),
        )),
      );
    }

    // Tell us if the list is just empty
    if (_journals.isEmpty) {
       return Scaffold(
        appBar: AppBar(title: const Text('Journal Entries')),
        body: const Center(child: Text('No journal entries found. The database query succeeded, but returned 0 records.', style: TextStyle(fontSize: 16))),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(title: const Text('Journal Entries')),
      body: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _journals.length,
        itemBuilder: (_, i) {
          final j = _journals[i];
          final lines = j['lines'] as List<dynamic>? ?? [];
          
          return Card(
            margin: const EdgeInsets.only(bottom: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(j['entry_no']?.toString() ?? 'N/A', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo)),
                  Text(j['date']?.toString().substring(0, 10) ?? '', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                ]),
                const SizedBox(height: 4),
                Text(j['description']?.toString() ?? '', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const Divider(),
                
                // Table Header
                Row(children: [
                  const Expanded(flex: 3, child: Text('Account', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                  Expanded(flex: 1, child: Text('Debit', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey[700]))),
                  Expanded(flex: 1, child: Text('Credit', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey[700]))),
                ]),
                const SizedBox(height: 8),
                
                // Table Rows
                ...lines.map((l) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(children: [
                    Expanded(flex: 3, child: Text('${l['account_code']} - ${l['account_name']}', style: const TextStyle(fontSize: 13))),
                    Expanded(flex: 1, child: Text((l['debit_amount'] ?? 0) > 0 ? '${l['debit_amount']}' : '', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, color: Colors.green))),
                    Expanded(flex: 1, child: Text((l['credit_amount'] ?? 0) > 0 ? '${l['credit_amount']}' : '', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, color: Colors.red))),
                  ]),
                )),
              ]),
            ),
          );
        },
      ),
    );
  }
}