// lib/screens/inventory.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'package:universal_html/html.dart' as html;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models.dart';
import '../utils.dart';
import 'inventory_ledger.dart';

String _formatQty(double quantity) {
  if (quantity == quantity.roundToDouble()) {
    return quantity.toStringAsFixed(0);
  }
  return quantity
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

// ═══════════════════════════════════════════════════════════════
// INVENTORY SCREEN
// ═══════════════════════════════════════════════════════════════
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});
  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  List<Product> _items = [];
  bool _loading = true;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch([String q = '']) async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final res = await http.get(
          Uri.parse('$kApiUrl/api/inventory?search=${Uri.encodeComponent(q)}'));
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _items = (json.decode(res.body)['data'] as List)
              .map((j) => Product.fromJson(j))
              .toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _totalCostValue =>
      _items.fold(0, (s, p) => s + (p.costPrice * p.quantity).round());
  int get _totalRetailValue =>
      _items.fold(0, (s, p) => s + (p.price * p.quantity).round());
  double get _totalUnits => _items.fold(0.0, (s, p) => s + p.quantity);

  // Directly save CSV using a Save dialogue
  // Directly save CSV using a Save dialogue
  // Directly save CSV using a Save dialogue
  // Export CSV handling both Web and Mobile
  Future<void> _exportCsv() async {
    if (_items.isEmpty) {
      showSnack(context, 'No products to export.', color: Colors.orange);
      return;
    }

    final buf = StringBuffer();
    buf.writeln(
        'id,sku,name,size,thickness,item_type,category,price,cost_price,quantity,barcode,allow_decimal');
    for (final p in _items) {
      buf.writeln(p.toCsvRow());
    }

    try {
      final bytes = Uint8List.fromList(utf8.encode(buf.toString()));
      final fileName =
          'inventory_export_${DateTime.now().toIso8601String().substring(0, 10)}.csv';

      // 1. WEB LOGIC
      if (kIsWeb) {
        final blob = html.Blob([bytes]);
        final url = html.Url.createObjectUrlFromBlob(blob);
        final anchor = html.document.createElement('a') as html.AnchorElement
          ..href = url
          ..style.display = 'none'
          ..download = fileName;
        html.document.body!.children.add(anchor);
        anchor.click();
        html.document.body!.children.remove(anchor);
        html.Url.revokeObjectUrl(url);
        if (mounted) {
          showSnack(context, 'CSV Downloaded Successfully!',
              color: Colors.green);
        }
        return;
      }

      // 2. ANDROID / IOS LOGIC (Using Share Sheet to bypass Scoped Storage)
      if (Platform.isAndroid || Platform.isIOS) {
        final tempDir = await getTemporaryDirectory();
        final file = File('${tempDir.path}/$fileName');
        await file.writeAsBytes(bytes);

        if (mounted) {
          final result = await SharePlus.instance.share(ShareParams(
              files: [XFile(file.path)],
              text: 'Modern Foam Inventory Export'));
          if (!mounted) return;
          if (result.status == ShareResultStatus.success) {
            showSnack(context, 'CSV Exported Successfully!',
                color: Colors.green);
          }
        }
        return;
      }

      // 3. DESKTOP LOGIC (Windows/Mac)
      final String? outputFile = await FilePicker.saveFile(
        dialogTitle: 'Save Inventory CSV',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['csv'],
        bytes: bytes,
      );

      if (outputFile != null) {
        final file = File(outputFile);
        await file.writeAsBytes(bytes);
        if (mounted) {
          showSnack(context, 'CSV Saved Successfully!', color: Colors.green);
        }
      }
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Failed to save CSV: $e', color: Colors.red);
      }
    }
  }

  // Directly save PDF
  Future<void> _exportPdf() async {
    if (_items.isEmpty) {
      showSnack(context, 'No products to export.', color: Colors.orange);
      return;
    }

    final doc = pw.Document();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.all(20),
      build: (pw.Context context) {
        return [
          pw.Center(
            child: pw.Text('INVENTORY REPORT',
                style:
                    pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          ),
          pw.SizedBox(height: 10),
          pw.Text('Date: ${DateTime.now().toIso8601String().substring(0, 10)}'),
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            headers: [
              'SKU',
              'Product Name',
              'Category',
              'Qty',
              'Cost (PKR)',
              'Sale (PKR)'
            ],
            data: _items
                .map((p) => [
                      p.sku,
                      '${p.name} ${p.size}',
                      p.category,
                      '${p.quantity}',
                      '${p.costPrice}',
                      '${p.price}',
                    ])
                .toList(),
            border: pw.TableBorder.all(color: PdfColors.grey400),
            headerStyle:
                pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
            cellStyle: pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
          ),
        ];
      },
    ));

    await Printing.layoutPdf(
        onLayout: (_) async => doc.save(),
        name:
            'Inventory_Export_${DateTime.now().toIso8601String().substring(0, 10)}.pdf');
  }

  Future<void> _importCsv() async {
    final authed = await requireManagerAuth(context);
    if (!authed) return;

    FilePickerResult? result;
    try {
      result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
      );
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Error picking file: $e', color: Colors.red);
      }
      return;
    }

    if (result == null || result.files.isEmpty) return;

    final bytes = result.files.first.bytes;
    if (bytes == null) {
      if (mounted) showSnack(context, 'Cannot read file.', color: Colors.red);
      return;
    }

    final content = utf8.decode(bytes);
    final lines =
        content.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return;

    final headers = _parseCsvRow(lines.first)
        .map((h) => h.trim().toLowerCase())
        .toList();
    int colIndex(String name, int fallback) {
      final i = headers.indexOf(name);
      return i >= 0 ? i : fallback;
    }

    final rows = lines.skip(1).toList();
    int updated = 0, errors = 0;

    for (final row in rows) {
      final cols = _parseCsvRow(row);
      if (cols.length < 10) {
        errors++;
        continue;
      }

      try {
        String val(String name, int fallback) {
          final i = colIndex(name, fallback);
          return i >= 0 && i < cols.length ? cols[i] : '';
        }

        final id = int.parse(val('id', 0));
        final barcode = val('barcode', -1);
        final allowDecimal = val('allow_decimal', 10).toLowerCase() == 'true';
        final body = json.encode({
          'sku': val('sku', 1),
          'name': val('name', 2),
          'size': val('size', 3),
          'thickness': val('thickness', 4),
          'item_type': val('item_type', 5),
          'category': val('category', 6),
          'price': int.tryParse(val('price', 7)) ?? 0,
          'cost_price': int.tryParse(val('cost_price', 8)) ?? 0,
          'quantity': double.tryParse(val('quantity', 9)) ?? 0,
          'stock_qty': double.tryParse(val('quantity', 9)) ?? 0,
          'barcode': barcode,
          'allow_decimal': allowDecimal,
        });

        final res = await http.put(
          Uri.parse('$kApiUrl/api/inventory/$id'),
          headers: {'Content-Type': 'application/json'},
          body: body,
        );

        if (res.statusCode == 200) {
          updated++;
        } else {
          errors++;
        }
      } catch (e) {
        errors++;
      }
    }

    if (mounted) {
      showSnack(
        context,
        '$updated products updated${errors > 0 ? ', $errors errors' : ''}',
        color: errors > 0 ? Colors.orange : kGreen,
      );
      _fetch(_searchCtrl.text);
    }
  }

  List<String> _parseCsvRow(String row) {
    final result = <String>[];
    final cur = StringBuffer();
    bool inQuote = false;
    for (int i = 0; i < row.length; i++) {
      final ch = row[i];
      if (ch == '"') {
        inQuote = !inQuote;
        continue;
      }
      if (ch == ',' && !inQuote) {
        result.add(cur.toString());
        cur.clear();
        continue;
      }
      cur.write(ch);
    }
    result.add(cur.toString());
    return result;
  }

  Future<void> _delete(Product p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Product'),
        content: Text('Delete "${p.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok == true) {
      final res = await http.delete(Uri.parse('$kApiUrl/api/inventory/${p.id}?user_id=${AppSession.userId}'));
      if (res.statusCode == 200) {
        _fetch();
      } else {
        final error = json.decode(res.body)['detail'] ?? 'Failed to delete product.';
        if (mounted) showSnack(context, error, color: Colors.red);
      }
    }
  }

  Future<void> _printBarcodes(Product p) async {
    if (p.sku.isEmpty) {
      showSnack(context, 'SKU is empty. Cannot generate barcode.', color: Colors.red);
      return;
    }

    int count = 1;
    final res = await showDialog<int>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController(text: '1');
        return AlertDialog(
          title: const Text('Print Barcodes'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Product: ${p.name}'),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: kField('Number of labels'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kGreen, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text) ?? 1),
              child: const Text('Generate PDF'),
            ),
          ],
        );
      }
    );

    if (res == null || res <= 0) return;
    count = res;

    final doc = pw.Document();
    
    // Label size for thermal printer (e.g., 50mm x 25mm)
    // 1 mm = 2.834 points
    const double width = 50 * 2.834;
    const double height = 25 * 2.834;

    for (int i = 0; i < count; i++) {
      doc.addPage(pw.Page(
        pageFormat: const PdfPageFormat(width, height, marginAll: 2 * 2.834),
        build: (pw.Context context) {
          return pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Text(p.name, style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold), maxLines: 1),
              pw.SizedBox(height: 2),
              pw.BarcodeWidget(
                barcode: pw.Barcode.code128(),
                data: p.sku,
                width: width * 0.8,
                height: height * 0.5,
                drawText: false,
              ),
              pw.SizedBox(height: 2),
              pw.Text(p.sku, style: const pw.TextStyle(fontSize: 6)),
              pw.Text('PKR ${p.price}', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
            ],
          );
        },
      ));
    }

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => doc.save(),
      name: 'Barcode_${p.sku}.pdf',
    );
  }

  Color _stockColor(double q) => q <= 0
      ? Colors.red
      : q <= 5
          ? Colors.orange
          : Colors.green;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Inventory'),
          actions: [
            IconButton(
              icon: const Icon(Icons.upload_file, color: Colors.white),
              tooltip: 'Import CSV (Manager)',
              onPressed: _importCsv,
            ),
            // Replaced single download button with a dropdown menu
            PopupMenuButton<String>(
              icon: const Icon(Icons.download, color: Colors.white),
              tooltip: 'Export Inventory',
              onSelected: (val) {
                if (val == 'csv') _exportCsv();
                if (val == 'pdf') _exportPdf();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'csv', child: Text('Export as CSV')),
                PopupMenuItem(value: 'pdf', child: Text('Export as PDF')),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.price_change, color: Colors.white),
              tooltip: 'Bulk Price Update',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const BulkPriceUpdateScreen()),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.tune, color: Colors.white),
              tooltip: 'Product Attributes',
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const ProductAttributesScreen()),
                );
                _fetch(_searchCtrl.text);
              },
            ),
          ],
        ),
        floatingActionButton: !AppSession.isManager ? null : FloatingActionButton.extended(
          backgroundColor: kGreen,
          icon: const Icon(Icons.add, color: Colors.white),
          label:
              const Text('Add Product', style: TextStyle(color: Colors.white)),
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AddEditProductScreen()),
            );
            _fetch();
          },
        ),
        body: Column(
          children: [
            if (!_loading && _items.isNotEmpty)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [kGreen, Colors.green[400]!],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: kGreen.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    _valTile('Units', _formatQty(_totalUnits), Icons.layers),
                    _vDivider(),
                    _valTile(
                        'Cost Value', 'PKR $_totalCostValue', Icons.money_off),
                    _vDivider(),
                    _valTile(
                        'Retail Value', 'PKR $_totalRetailValue', Icons.sell),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _fetch,
                decoration: kField('🔍 Search inventory...').copyWith(
                  filled: true,
                  fillColor: Colors.grey[100],
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                      ? const Center(child: Text('No products found.'))
                      : ListView.builder(
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final p = _items[i];
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 4),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: ListTile(
                                leading: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.green[50],
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Center(
                                    child: Text(
                                      p.name.isNotEmpty
                                          ? p.name[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: kGreen,
                                      ),
                                    ),
                                  ),
                                ),
                                title: Text(
                                  '${p.sku} - ${p.name} ${p.size}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(
                                  '${p.itemType}${p.thickness.isNotEmpty ? ' · ${p.thickness}' : ''}'
                                  '  |  Cost: PKR ${p.costPrice}  |  Price: PKR ${p.price}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _stockColor(p.quantity)
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        _formatQty(p.quantity),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: _stockColor(p.quantity),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.qr_code,
                                          color: Colors.black87, size: 20),
                                      tooltip: 'Print Barcodes',
                                      onPressed: () => _printBarcodes(p),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.history,
                                          color: Colors.teal, size: 20),
                                      tooltip: 'Stock Ledger',
                                      onPressed: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => InventoryLedgerScreen(product: p),
                                        ),
                                      ),
                                    ),
                                    if (AppSession.isManager) ...[
                                      IconButton(
                                        icon: const Icon(Icons.edit,
                                            color: Colors.blue, size: 20),
                                        onPressed: () async {
                                          await Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  AddEditProductScreen(
                                                      product: p),
                                            ),
                                          );
                                          _fetch();
                                        },
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete,
                                            color: Colors.red, size: 20),
                                        onPressed: () => _delete(p),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      );

  Widget _valTile(String label, String value, IconData icon) => Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white70, size: 16),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
          ],
        ),
      );

  Widget _vDivider() => Container(
        width: 1,
        height: 40,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        color: Colors.white24,
      );
}

// ═══════════════════════════════════════════════════════════════
// ADD / EDIT PRODUCT SCREEN
// ═══════════════════════════════════════════════════════════════
class AddEditProductScreen extends StatefulWidget {
  final Product? product;
  final ValueChanged<Product>? onProductCreated;
  const AddEditProductScreen({super.key, this.product, this.onProductCreated});
  @override
  State<AddEditProductScreen> createState() => _AddEditProductScreenState();
}

class _AddEditProductScreenState extends State<AddEditProductScreen> {
  final _skuCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _sizeCtrl = TextEditingController();
  final _thickCtrl = TextEditingController();
  final _typeCtrl = TextEditingController();
  final _catCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _taxCtrl = TextEditingController(text: '0');
  List<String> _categories = [];
  List<String> _itemTypes = [];
  List<String> _sizes = [];
  List<String> _thicknesses = [];
  bool _allowDecimal = false;
  bool _saving = false;
  bool _generatingSku = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      _skuCtrl.text = p.sku;
      _nameCtrl.text = p.name;
      _sizeCtrl.text = p.size;
      _thickCtrl.text = p.thickness;
      _typeCtrl.text = p.itemType;
      _catCtrl.text = p.category;
      _barcodeCtrl.text = p.barcode ?? '';
      _priceCtrl.text = '${p.price}';
      _costCtrl.text = '${p.costPrice}';
      _qtyCtrl.text = _formatQty(p.quantity);
      _taxCtrl.text = '${p.taxRate}';
      _allowDecimal = p.allowDecimal;
    }
    _fetchAttributes();
  }

  @override
  void dispose() {
    _skuCtrl.dispose();
    _nameCtrl.dispose();
    _sizeCtrl.dispose();
    _thickCtrl.dispose();
    _typeCtrl.dispose();
    _catCtrl.dispose();
    _barcodeCtrl.dispose();
    _priceCtrl.dispose();
    _costCtrl.dispose();
    _qtyCtrl.dispose();
    _taxCtrl.dispose();
    super.dispose();
  }

  List<String> _mergeSuggestions(List<dynamic>? existing, List<dynamic>? suggested) {
    final values = <String>{};
    for (final source in [existing ?? [], suggested ?? []]) {
      for (final value in source) {
        final text = '$value'.trim();
        if (text.isNotEmpty) values.add(text);
      }
    }
    return values.toList()..sort();
  }

  Future<void> _fetchAttributes() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/inventory/attributes'));
      if (!mounted || res.statusCode != 200) return;
      final data = json.decode(res.body) as Map<String, dynamic>;
      setState(() {
        _categories = _mergeSuggestions(data['categories'], data['suggested_categories']);
        _itemTypes = _mergeSuggestions(data['item_types'], data['suggested_item_types']);
        _sizes = _mergeSuggestions(data['sizes'], const []);
        _thicknesses = _mergeSuggestions(data['thicknesses'], data['suggested_thicknesses']);
      });
    } catch (_) {}
  }

  Widget _attributeField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required List<String> suggestions,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final filtered = suggestions
        .where((v) => v.toLowerCase().contains(controller.text.toLowerCase()))
        .take(8)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          decoration: kField(label, icon: icon),
          onChanged: (_) => setState(() {}),
        ),
        if (filtered.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final value = filtered[i];
                return ActionChip(
                  label: Text(value),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => controller.text = value),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty ||
        _catCtrl.text.trim().isEmpty ||
        _typeCtrl.text.trim().isEmpty ||
        _priceCtrl.text.trim().isEmpty) {
      showSnack(context, 'Name, category, type and price are required.',
          color: Colors.red);
      return;
    }
    setState(() => _saving = true);
    final body = json.encode({
      'sku': _skuCtrl.text.trim(),
      'name': _nameCtrl.text.trim(),
      'size': _sizeCtrl.text.trim(),
      'thickness': _thickCtrl.text.trim(),
      'item_type': _typeCtrl.text.trim(),
      'category': _catCtrl.text.trim(),
      'price': int.tryParse(_priceCtrl.text) ?? 0,
      'cost_price': int.tryParse(_costCtrl.text) ?? 0,
      'quantity': double.tryParse(_qtyCtrl.text) ?? 0,
      'stock_qty': double.tryParse(_qtyCtrl.text) ?? 0,
      'barcode': _barcodeCtrl.text.trim(),
      'tax_rate': double.tryParse(_taxCtrl.text) ?? 0,
      'allow_decimal': _allowDecimal,
    });
    try {
      final res = widget.product == null
          ? await http.post(
              Uri.parse('$kApiUrl/api/inventory?user_id=${AppSession.userId}'),
              headers: {'Content-Type': 'application/json'},
              body: body,
            )
          : await http.put(
              Uri.parse('$kApiUrl/api/inventory/${widget.product!.id}?user_id=${AppSession.userId}'),
              headers: {'Content-Type': 'application/json'},
              body: body,
            );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final newProduct = Product.fromJson(data['data'] ?? data);
        if (mounted) {
          showSnack(context, 'Saved!');
          widget.onProductCreated?.call(newProduct);
          Navigator.pop(context, newProduct);
        }
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error: $e', color: Colors.red);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _generateSku() async {
    if (_nameCtrl.text.trim().isEmpty &&
        _typeCtrl.text.trim().isEmpty &&
        _catCtrl.text.trim().isEmpty) {
      showSnack(context, 'Enter category/type and product name first.',
          color: Colors.orange);
      return;
    }

    setState(() => _generatingSku = true);
    try {
      final params = {
        'category': _catCtrl.text.trim(),
        'item_type': _typeCtrl.text.trim(),
        'name': _nameCtrl.text.trim(),
        'size': _sizeCtrl.text.trim(),
        'thickness': _thickCtrl.text.trim(),
      };
      final uri = Uri.parse('$kApiUrl/api/inventory/generate-sku')
          .replace(queryParameters: params);
      final res = await http.get(uri);
      if (!mounted) return;
      if (res.statusCode == 200) {
        _skuCtrl.text = json.decode(res.body)['sku'] ?? '';
        showSnack(context, 'SKU generated.');
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Could not generate SKU: $e', color: Colors.red);
    } finally {
      if (mounted) setState(() => _generatingSku = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.product == null ? 'Add Product' : 'Edit Product'),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _skuCtrl,
                decoration: kField('SKU (Unique Code) *', icon: Icons.qr_code)
                    .copyWith(
                  suffixIcon: IconButton(
                    tooltip: 'Generate SKU',
                    icon: _generatingSku
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_fix_high),
                    onPressed: _generatingSku ? null : _generateSku,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                decoration: kField('Product Name', icon: Icons.label),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _attributeField(
                      controller: _sizeCtrl,
                      label: 'Size e.g. 6x4',
                      icon: Icons.aspect_ratio,
                      suggestions: _sizes,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _attributeField(
                      controller: _thickCtrl,
                      label: 'Thickness e.g. 4"',
                      icon: Icons.height,
                      suggestions: _thicknesses,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _attributeField(
                      controller: _typeCtrl,
                      label: 'Product Type *',
                      icon: Icons.category,
                      suggestions: _itemTypes,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _attributeField(
                      controller: _catCtrl,
                      label: 'Category *',
                      icon: Icons.account_tree,
                      suggestions: _categories,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _barcodeCtrl,
                decoration: kField('Barcode (optional)', icon: Icons.qr_code_2),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _costCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: kField('Cost Price', icon: Icons.money_off),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: kField('Retail Price', icon: Icons.sell),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _qtyCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))
                ],
                decoration: kField('Stock Quantity', icon: Icons.inventory),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _taxCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: kField('Tax Rate (%)', icon: Icons.percent),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow decimal quantity'),
                subtitle: const Text(
                    'Use for foam sheets and other partial-unit stock'),
                value: _allowDecimal,
                activeThumbColor: kGreen,
                onChanged: (v) => setState(() => _allowDecimal = v),
              ),
              const SizedBox(height: 24),
              _saving
                  ? const Center(child: CircularProgressIndicator())
                  : greenBtn('Save Product', _save, icon: Icons.save),
            ],
          ),
        ),
      );
}

// ═══════════════════════════════════════════════════════════════
// BULK PRICE UPDATE SCREEN
// ═══════════════════════════════════════════════════════════════
class ProductAttributesScreen extends StatefulWidget {
  const ProductAttributesScreen({super.key});

  @override
  State<ProductAttributesScreen> createState() =>
      _ProductAttributesScreenState();
}

class _ProductAttributesScreenState extends State<ProductAttributesScreen> {
  bool _loading = true;
  Map<String, List<String>> _attrs = {
    'category': [],
    'item_type': [],
    'size': [],
    'thickness': [],
  };

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/inventory/attributes'));
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        setState(() {
          _attrs = {
            'category': _toStrings(data['categories']),
            'item_type': _toStrings(data['item_types']),
            'size': _toStrings(data['sizes']),
            'thickness': _toStrings(data['thicknesses']),
          };
        });
      }
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Could not load attributes.', color: Colors.red);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<String> _toStrings(dynamic values) {
    return (values as List<dynamic>? ?? [])
        .map((v) => '$v'.trim())
        .where((v) => v.isNotEmpty)
        .toList()
      ..sort();
  }

  String _label(String field) {
    switch (field) {
      case 'item_type':
        return 'Product Type';
      case 'size':
        return 'Size';
      case 'thickness':
        return 'Thickness';
      default:
        return 'Category';
    }
  }

  IconData _icon(String field) {
    switch (field) {
      case 'item_type':
        return Icons.category;
      case 'size':
        return Icons.aspect_ratio;
      case 'thickness':
        return Icons.height;
      default:
        return Icons.account_tree;
    }
  }

  Future<void> _rename(String field, String oldValue) async {
    final ctrl = TextEditingController(text: oldValue);
    final newValue = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Rename ${_label(field)}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: kField('New value', icon: _icon(field)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kGreen),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newValue == null || newValue.isEmpty || newValue == oldValue) return;

    try {
      final res = await http.put(
        Uri.parse('$kApiUrl/api/inventory/attributes/rename'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'field': field,
          'old_value': oldValue,
          'new_value': newValue,
        }),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        showSnack(context, '${data['updated'] ?? 0} products updated.');
        _fetch();
      } else {
        throw Exception(res.body);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Rename failed: $e', color: Colors.red);
    }
  }

  Widget _section(String field) {
    final values = _attrs[field] ?? [];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(_icon(field), color: kGreen),
            const SizedBox(width: 8),
            Text(_label(field),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const Spacer(),
            Text('${values.length}',
                style: TextStyle(color: Colors.grey[600], fontSize: 12)),
          ]),
          const SizedBox(height: 10),
          if (values.isEmpty)
            Text('No values yet.', style: TextStyle(color: Colors.grey[600]))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: values
                  .map((v) => ActionChip(
                        avatar: const Icon(Icons.edit, size: 16),
                        label: Text(v),
                        onPressed: () => _rename(field, v),
                      ))
                  .toList(),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Product Attributes'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh, color: Colors.white),
              onPressed: _fetch,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _fetch,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _section('category'),
                    _section('item_type'),
                    _section('size'),
                    _section('thickness'),
                  ],
                ),
              ),
      );
}

class BulkPriceUpdateScreen extends StatefulWidget {
  const BulkPriceUpdateScreen({super.key});
  @override
  State<BulkPriceUpdateScreen> createState() => _BulkPriceUpdateScreenState();
}

class _BulkPriceUpdateScreenState extends State<BulkPriceUpdateScreen> {
  List<String> _types = ['All'];
  String _selType = 'All';
  String _updType = 'percentage';
  String _field = 'price';
  final _valCtrl = TextEditingController(text: '0');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _fetchTypes();
  }

  Future<void> _fetchTypes() async {
    try {
      final res = await http.get(Uri.parse('$kApiUrl/api/inventory'));
      if (res.statusCode == 200) {
        final items = (json.decode(res.body)['data'] as List)
            .map((j) => Product.fromJson(j))
            .toList();
        final types = items.map((p) => p.itemType).toSet().toList()
          ..removeWhere((t) => t.isEmpty);
        if (mounted) setState(() => _types = ['All', ...types]);
      }
    } catch (_) {}
  }

  Future<void> _apply() async {
    setState(() => _saving = true);
    try {
      final payload = {
        'item_type': _selType == 'All' ? null : _selType,
        'update_type': _updType,
        'value': double.tryParse(_valCtrl.text) ?? 0,
        'update_field': _field,
      };
      final res = await http.post(
        Uri.parse('$kApiUrl/api/inventory/bulk-price-update'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(payload),
      );
      if (res.statusCode == 200 && mounted) {
        showSnack(context, 'Prices updated successfully!');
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
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Bulk Price Update')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Select Category'),
              DropdownButtonFormField<String>(
                initialValue: _selType,
                items: _types
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => setState(() => _selType = v!),
                decoration: kField('Category', icon: Icons.category),
              ),
              const SizedBox(height: 16),
              _sectionTitle('Update Type'),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _updType = 'percentage'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _updType == 'percentage'
                              ? kGreen
                              : Colors.grey[100],
                          borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(10)),
                          border: Border.all(color: Colors.grey[300]!),
                        ),
                        child: Center(
                          child: Text(
                            'Percentage (%)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _updType == 'percentage'
                                  ? Colors.white
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _updType = 'flat'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _updType == 'flat' ? kGreen : Colors.grey[100],
                          borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(10)),
                          border: Border.all(color: Colors.grey[300]!),
                        ),
                        child: Center(
                          child: Text(
                            'Flat Amount (PKR)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _updType == 'flat'
                                  ? Colors.white
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _valCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^-?\d*\.?\d*'))
                ],
                decoration: kField(
                  _updType == 'percentage'
                      ? 'e.g.  10  or  -5'
                      : 'Amount to add/subtract',
                  icon: _updType == 'percentage' ? Icons.percent : Icons.money,
                ),
              ),
              const SizedBox(height: 16),
              _sectionTitle('Apply To'),
              Row(
                children: [
                  for (final f in [
                    {'val': 'price', 'label': 'Sale Price'},
                    {'val': 'cost_price', 'label': 'Cost Price'},
                    {'val': 'both', 'label': 'Both'},
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: GestureDetector(
                          onTap: () => setState(() => _field = f['val']!),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: _field == f['val']
                                  ? kGreen
                                  : Colors.grey[100],
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.grey[300]!),
                            ),
                            child: Center(
                              child: Text(
                                f['label']!,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: _field == f['val']
                                      ? Colors.white
                                      : Colors.black87,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              _saving
                  ? const Center(child: CircularProgressIndicator())
                  : greenBtn('Apply Changes', _apply, icon: Icons.sync_alt),
            ],
          ),
        ),
      );

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    );
  }
}
