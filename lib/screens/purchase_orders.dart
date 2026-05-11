// lib/screens/purchase_orders.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models.dart';
import '../utils.dart';
import 'inventory.dart';

// Color constants to avoid const evaluation errors
class AppColors {
  static const Color orange50 = Color(0xFFFFF3E0);
  static const Color orange800 = Color(0xFFEF6C00);
  static const Color orange700 = Color(0xFFF57C00);
  static const Color grey50 = Color(0xFFFAFAFA);
  static const Color grey300 = Color(0xFFE0E0E0);
  static const Color grey600 = Color(0xFF757575);
  static const Color grey100 = Color(0xFFF5F5F5);
  static const Color grey500 = Color(0xFF9E9E9E);
  static const Color grey200 = Color(0xFFEEEEEE);
  static const Color grey400 = Color(0xFFBDBDBD);
  static const Color blue700 = Color(0xFF1976D2);
  static const Color blue300 = Color(0xFF64B5F6);
  static const Color blue50 = Color(0xFFE3F2FD);
  static const Color green50 = Color(0xFFE8F5E9);
  static const Color green700 = Color(0xFF388E3C);
}

// ═══════════════════════════════════════════════════════════════
// PURCHASE ORDERS SCREEN
// ═══════════════════════════════════════════════════════════════
class PurchaseOrdersScreen extends StatefulWidget {
  const PurchaseOrdersScreen({super.key});
  @override State<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}
class _PurchaseOrdersScreenState extends State<PurchaseOrdersScreen> {
  List<PurchaseOrder> _pos     = [];
  bool                _loading = true;

  @override void initState() { super.initState(); _fetch(); }

  Future<void> _fetch() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/purchase-orders'));
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _pos = (json.decode(res.body)['data'] as List)
              .map((j) => PurchaseOrder.fromJson(j)).toList();
          _loading = false;
        });
      }
    } catch (_) { 
      if (mounted) setState(() => _loading = false); 
    }
  }

  Future<void> _deletePO(PurchaseOrder po) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Purchase Order'),
        content: Text('Delete PO#${po.id} from ${po.supplier}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), 
              child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ));
    if (ok != true) return;
    
    try {
      final res = await http.delete(Uri.parse('$kApiUrl/api/purchase-orders/${po.id}?user_id=${AppSession.userId}'));
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Purchase order deleted.');
        _fetch();
      } else {
        final error = json.decode(res.body)['detail'] ?? 'Failed to delete PO.';
        if (mounted) showSnack(context, error, color: Colors.red);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    }
  }

  Future<void> _exportPOsToPdf() async {
    if (_pos.isEmpty) {
      showSnack(context, 'No purchase orders to export.');
      return;
    }
    
    final doc = pw.Document();
    
    for (final po in _pos) {
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(20),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text('PURCHASE ORDER #${po.id}',
                    style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
              ),
              pw.SizedBox(height: 10),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('PO Number:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      pw.Text('#${po.id}'),
                      pw.SizedBox(height: 5),
                      pw.Text('Date:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      pw.Text(po.date),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Supplier:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      pw.Text(po.supplier),
                      pw.SizedBox(height: 5),
                      pw.Text('Status:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      pw.Text(po.status),
                    ],
                  ),
                ],
              ),
              if (po.details.isNotEmpty) ...[
                pw.SizedBox(height: 10),
                pw.Text('Notes:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.Text(po.details),
              ],
              pw.SizedBox(height: 15),
              pw.Text('Items:', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 5),
              pw.TableHelper.fromTextArray(
                headers: ['Item', 'Qty', 'Cost', 'Total'],
                data: po.items.map((item) => [
                  item['item_desc']?.toString() ?? '',
                  item['qty_ordered']?.toString() ?? '0',
                  'PKR ${item['cost_price']}',
                  'PKR ${((item['qty_ordered'] as num?)?.toDouble() ?? 0) * ((item['cost_price'] as num?)?.toInt() ?? 0)}',
                ]).toList(),
                border: pw.TableBorder.all(color: PdfColors.grey400),
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                cellAlignment: pw.Alignment.centerLeft,
              ),
              pw.SizedBox(height: 15),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('TOTAL:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      pw.Text('PKR ${po.totalCost}',
                          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 20),
              pw.Divider(),
              pw.Center(
                child: pw.Text('Modern Foam Center - Purchase Order',
                    style: pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
              ),
            ],
          );
        },
      ));
    }
    
    await Printing.layoutPdf(
        onLayout: (_) async => doc.save(),
        name: 'Purchase_Orders_${DateTime.now().toIso8601String().substring(0, 10)}.pdf');
  }

  Future<void> _exportSinglePOToPdf(PurchaseOrder po) async {
    final doc = pw.Document();
    
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(20),
      build: (pw.Context context) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Center(
              child: pw.Text('PURCHASE ORDER #${po.id}',
                  style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 20),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Supplier:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text(po.supplier),
                    pw.SizedBox(height: 5),
                    pw.Text('Date:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text(po.date),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Status:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text(po.status),
                    pw.SizedBox(height: 5),
                    pw.Text('Payment:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('PKR ${po.paidAmount} / PKR ${po.totalCost}'),
                  ],
                ),
              ],
            ),
            if (po.details.isNotEmpty) ...[
              pw.SizedBox(height: 15),
              pw.Text('Notes:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              pw.Text(po.details),
            ],
            pw.SizedBox(height: 20),
            pw.TableHelper.fromTextArray(
              headers: ['#', 'Item Description', 'Qty', 'Unit Cost', 'Total'],
              data: po.items.asMap().entries.map((e) => [
                '${e.key + 1}',
                e.value['item_desc']?.toString() ?? '',
                e.value['qty_ordered']?.toString() ?? '0',
                'PKR ${e.value['cost_price']}',
                'PKR ${((e.value['qty_ordered'] as num?)?.toDouble() ?? 0) * ((e.value['cost_price'] as num?)?.toInt() ?? 0)}',
              ]).toList(),
              border: pw.TableBorder.all(color: PdfColors.grey400),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
              cellStyle: pw.TextStyle(fontSize: 10),
              columnWidths: {
                0: const pw.FixedColumnWidth(30),
                1: const pw.FlexColumnWidth(),
                2: const pw.FixedColumnWidth(50),
                3: const pw.FixedColumnWidth(70),
                4: const pw.FixedColumnWidth(70),
              },
            ),
            pw.SizedBox(height: 20),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Subtotal: PKR ${po.totalCost}'),
                    pw.Text('Paid: PKR ${po.paidAmount}'),
                    pw.Text('Remaining: PKR ${po.totalCost - po.paidAmount}',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 30),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Prepared by: _________________'),
                    pw.SizedBox(height: 20),
                    pw.Text('Received by: _________________'),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Date: _________________'),
                    pw.SizedBox(height: 20),
                    pw.Text('Signature: _________________'),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 20),
            pw.Divider(),
            pw.Center(
              child: pw.Text('Modern Foam Center',
                  style: pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
            ),
          ],
        );
      },
    ));
    
    await Printing.layoutPdf(
        onLayout: (_) async => doc.save(),
        name: 'PO_${po.id}_${po.supplier}.pdf');
  }

  Future<void> _exportPOToWhatsApp(BuildContext ctx, PurchaseOrder po) async {
    final buf = StringBuffer()
      ..writeln('📦 *PURCHASE ORDER #${po.id}*')
      ..writeln('📅 ${po.date}')
      ..writeln('🏢 Supplier: ${po.supplier}')
      ..writeln('─────────────────────');
    for (final item in po.items) {
      buf.writeln('${item['qty_ordered']}x ${item['item_desc']}');
      buf.writeln('  Unit Cost: PKR ${item['cost_price']}');
    }
    buf.writeln('─────────────────────');
    buf.writeln('💰 *TOTAL COST: PKR ${po.totalCost}*');
    if (po.details.isNotEmpty) {
      buf.writeln('📝 Notes: ${po.details}');
    }
    buf.writeln('\nGenerated by Modern Foam Center');

    final enc = Uri.encodeComponent(buf.toString());
    // We can use a universal WhatsApp link
    final web = Uri.parse('https://wa.me/?text=$enc');
    if (await canLaunchUrl(web)) {
      await launchUrl(web, mode: LaunchMode.externalApplication);
    } else if (ctx.mounted) {
      showSnack(ctx, 'WhatsApp not found.', color: Colors.red);
    }
  }

  Color _statusColor(String s) =>
      s == 'Completed' ? Colors.green : s == 'Partial' ? Colors.orange : s == 'Paid' ? Colors.blue : Colors.blue;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Purchase Orders'),
      actions: [
        IconButton(
          icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
          tooltip: 'Export All to PDF',
          onPressed: _exportPOsToPdf,
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      backgroundColor: kGreen,
      icon: const Icon(Icons.add, color: Colors.white),
      label: const Text('Create PO', style: TextStyle(color: Colors.white)),
      onPressed: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const CreatePOScreen()));
        _fetch();
      },
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _pos.isEmpty
            ? const Center(child: Text('No purchase orders.'))
            : RefreshIndicator(
                onRefresh: _fetch,
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _pos.length,
                  itemBuilder: (_, i) {
                    final po = _pos[i];
                    final canDelete = po.status == 'Pending' && po.paidAmount == 0;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            CircleAvatar(backgroundColor: AppColors.orange50,
                              child: Text('PO', style: TextStyle(color: AppColors.orange800, fontWeight: FontWeight.bold))),
                            const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('PO#${po.id}  —  ${po.supplier}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              Text('${po.date}  |  ${po.items.length} item(s)  |  PKR ${po.totalCost}',
                                  style: TextStyle(color: AppColors.grey600, fontSize: 12)),
                            ])),
                            Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: _statusColor(po.status).withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
                              child: Text(po.status, style: TextStyle(color: _statusColor(po.status), fontWeight: FontWeight.bold, fontSize: 12))),
                            IconButton(
                              icon: const Icon(Icons.picture_as_pdf, color: Colors.red, size: 20),
                              tooltip: 'Export PO as PDF',
                              onPressed: () => _exportSinglePOToPdf(po),
                            ),
                            IconButton(
                              icon: const Icon(Icons.send, color: Color(0xFF25D366), size: 20),
                              tooltip: 'Send PO via WhatsApp',
                              onPressed: () => _exportPOToWhatsApp(context, po),
                            ),
                            if (canDelete) ...[
                              IconButton(
                                icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                onPressed: () => _deletePO(po),
                                tooltip: 'Delete PO',
                              ),
                            ],
                          ]),
                          // Items preview
                          const SizedBox(height: 8),
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          ...po.items.take(3).map((item) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(children: [
                              Expanded(child: Text(
                                '${item['qty_ordered']}x ${item['item_desc']}',
                                style: const TextStyle(fontSize: 12),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              )),
                              Text('PKR ${((item['qty_ordered'] as num?)?.toDouble() ?? 0) * ((item['cost_price'] as num?)?.toInt() ?? 0)}',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            ]),
                          )),
                          if (po.items.length > 3)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text('+ ${po.items.length - 3} more items...',
                                  style: TextStyle(color: AppColors.grey600, fontSize: 11)),
                            ),
                          if (po.status != 'Completed' && po.status != 'Paid') ...[
                            const SizedBox(height: 8),
                            Row(children: [
                              OutlinedButton.icon(
                                icon: const Icon(Icons.edit, size: 16),
                                label: const Text('Edit PO'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.blue700,
                                  side: const BorderSide(color: AppColors.blue300),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                onPressed: () async {
                                  await Navigator.push(context, MaterialPageRoute(builder: (_) => EditPOScreen(po: po)));
                                  _fetch();
                                },
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.inventory_2, size: 16, color: Colors.white),
                                label: const Text('Receive', style: TextStyle(color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: kGreen,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                onPressed: () async {
                                  await Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiveStockScreen(po: po)));
                                  _fetch();
                                },
                              ),
                            ]),
                          ],
                        ]),
                      ),
                    );
                  }),
              ),
  );
}

// ═══════════════════════════════════════════════════════════════
// PRODUCT PICKER SHEET
// ═══════════════════════════════════════════════════════════════
class _ProductPickerSheet extends StatefulWidget {
  final List<Product> inventory;
  final bool forPO;
  const _ProductPickerSheet({required this.inventory, this.forPO = false});
  @override State<_ProductPickerSheet> createState() => _ProductPickerSheetState();
}
class _ProductPickerSheetState extends State<_ProductPickerSheet> {
  String _q = '';
  final Map<int, int> _qty = {};

  List<Product> get _filtered => widget.inventory.where((p) {
    final q = _q.toLowerCase();
    return p.name.toLowerCase().contains(q) ||
           p.size.toLowerCase().contains(q) ||
           p.itemType.toLowerCase().contains(q) ||
           p.sku.toLowerCase().contains(q) ||
           p.thickness.toLowerCase().contains(q);
  }).toList();

  void _confirm(Product p) {
    final qty = _qty[p.id] ?? 1;
    Navigator.pop(context, {'product': p, 'qty': qty});
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    Container(margin: const EdgeInsets.only(top: 12), width: 40, height: 4,
        decoration: BoxDecoration(color: AppColors.grey300, borderRadius: BorderRadius.circular(2))),
    Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(children: [
        Expanded(child: TextField(
          autofocus: true,
          onChanged: (v) => setState(() => _q = v),
          decoration: kField('🔍 Search product...').copyWith(
            filled: true, fillColor: AppColors.grey100,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
        )),
        if (widget.forPO) ...[
          const SizedBox(width: 8),
          ElevatedButton.icon(
            icon: const Icon(Icons.add, color: Colors.white, size: 18),
            label: const Text('New', style: TextStyle(color: Colors.white, fontSize: 13)),
            style: ElevatedButton.styleFrom(
              backgroundColor: kGreen,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              final result = await Navigator.push<Product>(context,
                MaterialPageRoute(builder: (_) => const AddEditProductScreen()));
              if (result != null && context.mounted) {
                Navigator.pop(context, {'product': result, 'qty': 1});
              }
            },
          ),
        ],
      ])),
    if (_filtered.isEmpty)
      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.search_off, size: 56, color: AppColors.grey300),
        const SizedBox(height: 10),
        Text(_q.isEmpty ? 'No products in inventory.' : 'No results for "$_q"',
            style: const TextStyle(color: AppColors.grey500)),
        if (widget.forPO) ...[
          const SizedBox(height: 16),
          ElevatedButton.icon(
            icon: const Icon(Icons.add, color: Colors.white),
            label: Text(_q.isNotEmpty ? 'Add "$_q" as new product' : 'Add new product',
                style: const TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(backgroundColor: kGreen, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () async {
              final result = await Navigator.push<Product>(context,
                MaterialPageRoute(builder: (_) => const AddEditProductScreen()));
              if (result != null && context.mounted) {
                Navigator.pop(context, {'product': result, 'qty': 1});
              }
            },
          ),
        ],
      ]))
    else
      Expanded(child: ListView.builder(
          itemCount: _filtered.length,
          itemBuilder: (_, i) {
            final p   = _filtered[i];
            final qty = _qty[p.id] ?? 1;
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p.sku} - ${p.name} ${p.size}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    Text('${p.thickness.isNotEmpty ? '${p.thickness} · ' : ''}${p.itemType}',
                        style: TextStyle(color: AppColors.grey600, fontSize: 11)),
                    Text('Cost: PKR ${p.costPrice} | Sale: PKR ${p.price}',
                        style: TextStyle(color: AppColors.grey600, fontSize: 11)),
                  ])),
                  if (widget.forPO) ...[
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      InkWell(
                        onTap: qty > 1 ? () => setState(() => _qty[p.id] = qty - 1) : null,
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          width: 28, height: 28,
                          decoration: BoxDecoration(color: qty > 1 ? AppColors.orange50 : AppColors.grey100, borderRadius: BorderRadius.circular(6)),
                          child: Icon(Icons.remove, size: 16, color: qty > 1 ? AppColors.orange700 : AppColors.grey400),
                        ),
                      ),
                      Container(width: 36, alignment: Alignment.center,
                        child: Text('$qty', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
                      InkWell(
                        onTap: () => setState(() => _qty[p.id] = qty + 1),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          width: 28, height: 28,
                          decoration: BoxDecoration(color: AppColors.green50, borderRadius: BorderRadius.circular(6)),
                          child: Icon(Icons.add, size: 16, color: AppColors.green700),
                        ),
                      ),
                    ]),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () => _confirm(p),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kGreen, minimumSize: const Size(58, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('Add', style: TextStyle(color: Colors.white, fontSize: 13)),
                    ),
                  ] else
                    IconButton(
                      icon: const Icon(Icons.add_circle, color: kGreen, size: 28),
                      onPressed: () => Navigator.pop(context, {'product': p, 'qty': 1}),
                    ),
                ])));
          })),
  ]);
}

// ═══════════════════════════════════════════════════════════════
// CREATE PURCHASE ORDER SCREEN
// ═══════════════════════════════════════════════════════════════
class CreatePOScreen extends StatefulWidget {
  const CreatePOScreen({super.key});
  @override State<CreatePOScreen> createState() => _CreatePOScreenState();
}
class _CreatePOScreenState extends State<CreatePOScreen> {
  final _supplierCtrl = TextEditingController();
  final _detailsCtrl  = TextEditingController();
  List<Product>              _inventory = [];
  List<Vendor>               _vendors   = [];
  Vendor?                    _selectedVendor;
  final List<Map<String, dynamic>> _poItems   = [];
  bool _saving = false;
  bool _fetchingVendors = true;

  final Map<int, TextEditingController> _qtyCtrlMap  = {};
  final Map<int, TextEditingController> _costCtrlMap = {};

  @override void initState() { 
    super.initState(); 
    _fetchInventory(); 
    _fetchVendors();
  }

  @override
  void dispose() {
    for (final c in _qtyCtrlMap.values) { c.dispose(); }
    for (final c in _costCtrlMap.values) { c.dispose(); }
    _supplierCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchInventory() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/inventory'));
      if (res.statusCode == 200) {
        setState(() => _inventory = (json.decode(res.body)['data'] as List)
            .map((j) => Product.fromJson(j)).toList());
      }
    } catch (_) {}
  }

  Future<void> _fetchVendors() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/vendors'));
      if (res.statusCode == 200) {
        setState(() {
          _vendors = (json.decode(res.body)['data'] as List)
              .map((j) => Vendor.fromJson(j)).toList();
          _fetchingVendors = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _fetchingVendors = false);
    }
  }

  Future<void> _openPicker() async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.75, maxChildSize: 0.95,
        builder: (_, __) => _ProductPickerSheet(inventory: _inventory, forPO: true),
      ),
    );
    if (result == null) return;
    if (!mounted) return;

    final selected = result['product'] as Product;
    final pickedQty = result['qty'] as int;

    if (_poItems.any((x) => (x['product'] as Product).id == selected.id)) {
      showSnack(context, '${selected.name} already added.', color: Colors.orange);
      return;
    }

    await _fetchInventory();
    if (!mounted) return;

    setState(() {
      _poItems.add({'product': selected, 'qty': pickedQty.toDouble(), 'cost': selected.costPrice});
      _qtyCtrlMap[selected.id]  = TextEditingController(text: '$pickedQty');
      _costCtrlMap[selected.id] = TextEditingController(text: '${selected.costPrice}');
    });
  }

  double get _total => _poItems.fold(0.0, (s, i) => s + (i['qty'] as double) * (i['cost'] as int));

  Future<void> _save() async {
    if ((_selectedVendor == null && _supplierCtrl.text.isEmpty) || _poItems.isEmpty) {
      showSnack(context, 'Select/Add vendor and at least one item.', color: Colors.red); return;
    }
    setState(() => _saving = true);
    final payload = {
      'supplier': _selectedVendor?.name ?? _supplierCtrl.text,
      'vendor_id': _selectedVendor?.id,
      'details':  _detailsCtrl.text,
      'items': _poItems.map((i) {
        final p = i['product'] as Product;
        final fullDesc = '${p.sku} - ${p.name} ${p.size}${p.thickness.isNotEmpty ? ' ${p.thickness}' : ''} (${p.itemType})';
        return {'item_id': p.id, 'item_desc': fullDesc,
          'qty_ordered': i['qty'], 'cost_price': i['cost'], 'sale_price': p.price};
      }).toList(),
    };
    try {
      final res = await http.post(Uri.parse('$kApiUrl/api/purchase-orders'),
          headers: {'Content-Type': 'application/json'}, body: json.encode(payload));
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Purchase order created!');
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
    appBar: AppBar(title: const Text('Create Purchase Order')),
    body: Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_fetchingVendors)
          const LinearProgressIndicator()
        else
          DropdownButtonFormField<Vendor>(
            value: _selectedVendor,
            decoration: kField('Select Vendor', icon: Icons.person),
            items: _vendors.map((v) => DropdownMenuItem(
              value: v,
              child: Text(v.name),
            )).toList(),
            onChanged: (v) => setState(() {
              _selectedVendor = v;
              if (v != null) _supplierCtrl.text = v.name;
            }),
          ),
        const SizedBox(height: 10),
        if (_selectedVendor == null)
          TextField(controller: _supplierCtrl, decoration: kField('Vendor Name (New)', icon: Icons.business)),
        const SizedBox(height: 10),
        TextField(controller: _detailsCtrl, maxLines: 2, decoration: kField('Notes / Details (optional)')),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Products', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_poItems.isNotEmpty) Text('${_poItems.length} item(s)', style: TextStyle(fontSize: 12, color: AppColors.grey600)),
          ]),
          ElevatedButton.icon(
            icon: const Icon(Icons.add, color: Colors.white, size: 18),
            label: const Text('Add Item', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(backgroundColor: kGreen,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: _openPicker,
          ),
        ]),
        const SizedBox(height: 10),
        if (_poItems.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: AppColors.grey50, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.grey200)),
            child: Column(children: [
              const Icon(Icons.add_shopping_cart, size: 48, color: AppColors.grey300),
              const SizedBox(height: 8),
              Text('Tap "Add Item" to search products.\nCan\'t find a product? You can add it from there.',
                  style: TextStyle(color: AppColors.grey500, fontSize: 13), textAlign: TextAlign.center),
            ])),
        ..._poItems.asMap().entries.map((e) {
          final idx  = e.key;
          final item = e.value;
          final p    = item['product'] as Product;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p.sku} - ${p.name} ${p.size}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    Text('${p.thickness.isNotEmpty ? '${p.thickness} · ' : ''}${p.itemType}',
                        style: TextStyle(color: AppColors.grey600, fontSize: 11)),
                    Text('Cost: PKR ${item['cost']} | Sale: PKR ${p.price}',
                        style: TextStyle(color: AppColors.grey600, fontSize: 11)),
                  ])),
                  IconButton(icon: const Icon(Icons.close, color: Colors.red, size: 20),
                    onPressed: () => setState(() {
                      _qtyCtrlMap.remove(p.id);
                      _costCtrlMap.remove(p.id);
                      _poItems.removeAt(idx);
                    })),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(
                    controller: _qtyCtrlMap[p.id],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                    onChanged: (v) => setState(() => _poItems[idx]['qty'] = double.tryParse(v) ?? 1.0),
                    decoration: const InputDecoration(labelText: 'Qty',
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder()),
                  )),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: TextField(
                    controller: _costCtrlMap[p.id],
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (v) => setState(() => _poItems[idx]['cost'] = int.tryParse(v) ?? 0),
                    decoration: const InputDecoration(labelText: 'Cost Price (PKR)',
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder()),
                  )),
                  const SizedBox(width: 10),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('Subtotal', style: TextStyle(fontSize: 10, color: AppColors.grey500)),
                    Text('PKR ${((item['qty'] as double) * (item['cost'] as int)).toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: kGreen, fontSize: 13)),
                  ]),
                ]),
              ])));
        }),
      ])),
      Container(padding: const EdgeInsets.all(16), color: Colors.white,
        child: SafeArea(child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('${_poItems.length} item(s)', style: TextStyle(color: AppColors.grey600, fontSize: 13)),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const Text('Total Cost', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              Text('PKR ${_total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22, color: kGreen)),
            ]),
          ]),
          const SizedBox(height: 10),
          _saving ? const Center(child: CircularProgressIndicator()) : greenBtn('Save Purchase Order', _save, icon: Icons.save),
        ]))),
    ]),
  );
}

// ═══════════════════════════════════════════════════════════════
// EDIT PURCHASE ORDER SCREEN
// ═══════════════════════════════════════════════════════════════
class EditPOScreen extends StatefulWidget {
  final PurchaseOrder po;
  const EditPOScreen({super.key, required this.po});
  @override State<EditPOScreen> createState() => _EditPOScreenState();
}
class _EditPOScreenState extends State<EditPOScreen> {
  late TextEditingController _supplierCtrl;
  late TextEditingController _detailsCtrl;
  List<Product>              _inventory = [];
  List<Vendor>               _vendors   = [];
  Vendor?                    _selectedVendor;
  final List<Map<String, dynamic>> _poItems   = [];
  bool _saving = false;
  bool _fetchingVendors = true;

  final Map<int, TextEditingController> _qtyCtrlMap  = {};
  final Map<int, TextEditingController> _costCtrlMap = {};

  @override
  void initState() {
    super.initState();
    _supplierCtrl = TextEditingController(text: widget.po.supplier);
    _detailsCtrl  = TextEditingController(text: widget.po.details);

    for (final item in widget.po.items) {
      final tempProduct = Product(
        id:        item['item_id'] as int? ?? 0,
        sku:       item['sku'] as String? ?? '',
        name:      (item['item_desc'] as String? ?? '').split(' - ').first,
        size:      '',
        thickness: '',
        itemType:  '',
        category:  '',
        price:     (item['sale_price'] as num?)?.toInt() ?? 0,
        costPrice: (item['cost_price'] as num?)?.toInt() ?? 0,
        quantity:  999,
        stockQty:  999,
      );
      final qty  = (item['qty_ordered'] as num?)?.toDouble() ?? 1.0;
      final cost = (item['cost_price']  as num?)?.toInt() ?? 0;
      _poItems.add({'product': tempProduct, 'qty': qty, 'cost': cost, 'po_item_id': item['id']});
      _qtyCtrlMap[tempProduct.id]  = TextEditingController(text: '$qty');
      _costCtrlMap[tempProduct.id] = TextEditingController(text: '$cost');
    }

    _fetchInventory();
    _fetchVendors();
  }

  @override
  void dispose() {
    _supplierCtrl.dispose(); _detailsCtrl.dispose();
    for (final c in _qtyCtrlMap.values) { c.dispose(); }
    for (final c in _costCtrlMap.values) { c.dispose(); }
    super.dispose();
  }

  Future<void> _fetchInventory() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/inventory'));
      if (res.statusCode == 200 && mounted) {
        setState(() => _inventory = (json.decode(res.body)['data'] as List)
            .map((j) => Product.fromJson(j)).toList());
      }
    } catch (_) {}
  }

  Future<void> _fetchVendors() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/vendors'));
      if (res.statusCode == 200) {
        final List<Vendor> vs = (json.decode(res.body)['data'] as List)
            .map((j) => Vendor.fromJson(j)).toList();
        setState(() {
          _vendors = vs;
          _fetchingVendors = false;
          _selectedVendor = vs.where((v) => v.id == widget.po.vendorId).firstOrNull;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _fetchingVendors = false);
    }
  }

  Future<void> _openPicker() async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.75, maxChildSize: 0.95,
        builder: (_, __) => _ProductPickerSheet(inventory: _inventory, forPO: true),
      ),
    );
    if (result == null) return;
    if (!mounted) return;

    final selected  = result['product'] as Product;
    final pickedQty = result['qty'] as int;

    if (_poItems.any((x) => (x['product'] as Product).id == selected.id)) {
      showSnack(context, '${selected.name} already added.', color: Colors.orange);
      return;
    }
    await _fetchInventory();
    if (!mounted) return;
    setState(() {
      _poItems.add({'product': selected, 'qty': pickedQty.toDouble(), 'cost': selected.costPrice});
      _qtyCtrlMap[selected.id]  = TextEditingController(text: '$pickedQty');
      _costCtrlMap[selected.id] = TextEditingController(text: '${selected.costPrice}');
    });
  }

  double get _total => _poItems.fold(0.0, (s, i) => s + (i['qty'] as double) * (i['cost'] as int));

  Future<void> _save() async {
    if ((_selectedVendor == null && _supplierCtrl.text.isEmpty) || _poItems.isEmpty) {
      showSnack(context, 'Select/Add supplier and at least one item.', color: Colors.red); return;
    }
    setState(() => _saving = true);
    final payload = {
      'supplier': _selectedVendor?.name ?? _supplierCtrl.text,
      'vendor_id': _selectedVendor?.id,
      'details':  _detailsCtrl.text,
      'items': _poItems.map((i) {
        final p = i['product'] as Product;
        final fullDesc = '${p.sku} - ${p.name} ${p.size}${p.thickness.isNotEmpty ? ' ${p.thickness}' : ''} (${p.itemType})';
        return {
          'po_item_id': i['po_item_id'],
          'item_id':    p.id,
          'item_desc':  fullDesc,
          'qty_ordered': i['qty'],
          'cost_price':  i['cost'],
          'sale_price':  p.price,
        };
      }).toList(),
    };
    try {
      final res = await http.put(
        Uri.parse('$kApiUrl/api/purchase-orders/${widget.po.id}'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(payload),
      );
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Purchase order updated!');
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
    appBar: AppBar(title: Text('Edit PO#${widget.po.id}')),
    body: Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_fetchingVendors)
          const LinearProgressIndicator()
        else
          DropdownButtonFormField<Vendor>(
            value: _selectedVendor,
            decoration: kField('Select Vendor', icon: Icons.person),
            items: _vendors.map((v) => DropdownMenuItem(
              value: v,
              child: Text(v.name),
            )).toList(),
            onChanged: (v) => setState(() {
              _selectedVendor = v;
              if (v != null) _supplierCtrl.text = v.name;
            }),
          ),
        const SizedBox(height: 10),
        if (_selectedVendor == null)
          TextField(controller: _supplierCtrl, decoration: kField('Vendor Name (New)', icon: Icons.business)),
        const SizedBox(height: 10),
        TextField(controller: _detailsCtrl, maxLines: 2, decoration: kField('Notes / Details (optional)')),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Products', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text('${_poItems.length} item(s)', style: TextStyle(fontSize: 12, color: AppColors.grey600)),
          ]),
          ElevatedButton.icon(
            icon: const Icon(Icons.add, color: Colors.white, size: 18),
            label: const Text('Add Item', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(backgroundColor: kGreen,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: _openPicker,
          ),
        ]),
        const SizedBox(height: 10),
        ..._poItems.asMap().entries.map((e) {
          final idx  = e.key;
          final item = e.value;
          final p    = item['product'] as Product;
          final isNew = item['po_item_id'] == null;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${p.sku} - ${p.name} ${p.size}'.trim(),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
                      if (isNew)
                        Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: AppColors.blue50, borderRadius: BorderRadius.circular(4)),
                          child: Text('NEW', style: TextStyle(color: AppColors.blue700, fontSize: 10, fontWeight: FontWeight.bold))),
                    ]),
                    Text('${p.thickness.isNotEmpty ? '${p.thickness} · ' : ''}${p.itemType}',
                        style: TextStyle(color: AppColors.grey600, fontSize: 11)),
                    Text('Cost: PKR ${item['cost']} | Sale: PKR ${p.price}',
                        style: TextStyle(color: AppColors.grey600, fontSize: 11)),
                  ])),
                  IconButton(icon: const Icon(Icons.close, color: Colors.red, size: 20),
                    onPressed: () => setState(() {
                      _qtyCtrlMap.remove(p.id);
                      _costCtrlMap.remove(p.id);
                      _poItems.removeAt(idx);
                    })),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(
                    controller: _qtyCtrlMap[p.id],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                    onChanged: (v) => setState(() => _poItems[idx]['qty'] = double.tryParse(v) ?? 1.0),
                    decoration: const InputDecoration(labelText: 'Qty',
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder()),
                  )),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: TextField(
                    controller: _costCtrlMap[p.id],
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (v) => setState(() => _poItems[idx]['cost'] = int.tryParse(v) ?? 0),
                    decoration: const InputDecoration(labelText: 'Cost Price (PKR)',
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder()),
                  )),
                  const SizedBox(width: 10),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('Subtotal', style: TextStyle(fontSize: 10, color: AppColors.grey500)),
                    Text('PKR ${((item['qty'] as double) * (item['cost'] as int)).toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: kGreen, fontSize: 13)),
                  ]),
                ]),
              ])));
        }),
      ])),
      Container(padding: const EdgeInsets.all(16), color: Colors.white,
        child: SafeArea(child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('${_poItems.length} item(s)', style: TextStyle(color: AppColors.grey600, fontSize: 13)),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const Text('Total Cost', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              Text('PKR ${_total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22, color: kGreen)),
            ]),
          ]),
          const SizedBox(height: 10),
          _saving ? const Center(child: CircularProgressIndicator()) : greenBtn('Update Purchase Order', _save, icon: Icons.save),
        ]))),
    ]),
  );
}

// ═══════════════════════════════════════════════════════════════
// RECEIVE STOCK SCREEN
// ═══════════════════════════════════════════════════════════════
class ReceiveStockScreen extends StatefulWidget {
  final PurchaseOrder po;
  const ReceiveStockScreen({super.key, required this.po});
  @override State<ReceiveStockScreen> createState() => _ReceiveStockScreenState();
}
class _ReceiveStockScreenState extends State<ReceiveStockScreen> {
  late Map<int, TextEditingController> _ctrlMap;
  bool _saving = false;
  List<Warehouse> _warehouses = [];
  int _selectedWarehouseId = 1;

  @override
  void initState() {
    super.initState();
    _ctrlMap = {for (final i in widget.po.items) i['id'] as int: TextEditingController(text: '0')};
    _fetchWarehouses();
  }

  Future<void> _fetchWarehouses() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/warehouses'));
      if (res.statusCode == 200) {
        setState(() {
          _warehouses = (json.decode(res.body)['data'] as List)
              .map((j) => Warehouse.fromJson(j))
              .toList();
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final c in _ctrlMap.values) { c.dispose(); }
    super.dispose();
  }

  Future<void> _receive() async {
    setState(() => _saving = true);
    try {
      final payload = {
        'po_id': widget.po.id,
        'warehouse_id': _selectedWarehouseId,
        'items': widget.po.items.map((i) => {
          'po_item_id':   i['id'],
          'item_id':      i['item_id'],
          'qty_received': double.tryParse(_ctrlMap[i['id'] as int]?.text ?? '0') ?? 0.0,
        }).toList(),
      };
      final res = await http.post(Uri.parse('$kApiUrl/api/purchase-orders/receive'),
          headers: {'Content-Type': 'application/json'}, body: json.encode(payload));
      if (res.statusCode == 200 && mounted) {
        final d = json.decode(res.body);
        showSnack(context, 'Stock received! PO is now ${d['po_status']}.');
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
    appBar: AppBar(title: Text('Receive Stock — PO#${widget.po.id}')),
    body: Column(children: [
      Padding(padding: const EdgeInsets.all(12),
        child: Card(child: Padding(padding: const EdgeInsets.all(12),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Supplier: ${widget.po.supplier}', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(widget.po.date, style: TextStyle(color: AppColors.grey600)),
            ]),
            Text(widget.po.status, style: TextStyle(color: AppColors.orange700, fontWeight: FontWeight.bold)),
          ])))),
      if (_warehouses.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: DropdownButtonFormField<int>(
            value: _selectedWarehouseId,
            decoration: kField('Receive into Warehouse', icon: Icons.warehouse),
            items: _warehouses
                .map((w) => DropdownMenuItem(
                      value: w.id,
                      child: Text(w.name),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _selectedWarehouseId = v);
              }
            },
          ),
        ),
      Expanded(child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: widget.po.items.length,
        itemBuilder: (_, i) {
          final item      = widget.po.items[i];
          final poItemId  = item['id'] as int;
          final ordered   = (item['qty_ordered']  as num).toDouble();
          final received  = (item['qty_received'] as num).toDouble();
          final remaining = ordered - received;
          return Card(margin: const EdgeInsets.only(bottom: 8),
            child: Padding(padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['item_desc'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 6),
                Text('Ordered: $ordered  |  Received: $received  |  Remaining: ${remaining.toStringAsFixed(2)}',
                    style: TextStyle(color: AppColors.grey600, fontSize: 12)),
                const SizedBox(height: 8),
                Row(children: [
                  const Text('Receiving now:  ', style: TextStyle(fontWeight: FontWeight.w600)),
                  SizedBox(width: 100, child: TextField(
                    controller: _ctrlMap[poItemId],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                    decoration: const InputDecoration(
                        suffixText: 'unit',
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder()),
                  )),
                ]),
              ])));
        })),
      Container(padding: const EdgeInsets.all(16), color: Colors.white,
        child: SafeArea(child: _saving
            ? const Center(child: CircularProgressIndicator())
            : greenBtn('Update Stock', _receive, icon: Icons.inventory_2))),
    ]),
  );
}
