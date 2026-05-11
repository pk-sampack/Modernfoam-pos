// lib/models.dart

class Warehouse {
  final int id;
  final String name;
  final String address;
  final bool isActive;

  Warehouse({required this.id, required this.name, this.address = '', this.isActive = true});

  factory Warehouse.fromJson(Map<String, dynamic> j) => Warehouse(
    id: j['id'] ?? 0,
    name: j['name'] ?? '',
    address: j['address'] ?? '',
    isActive: j['is_active'] ?? true,
  );
}

class StockLevel {
  final int warehouseId;
  final int productId;
  final double quantity;
  final String warehouseName;
  final String productName;
  final String sku;

  StockLevel({
    required this.warehouseId,
    required this.productId,
    required this.quantity,
    required this.warehouseName,
    required this.productName,
    required this.sku,
  });

  factory StockLevel.fromJson(Map<String, dynamic> j) => StockLevel(
    warehouseId: j['warehouse_id'] ?? 0,
    productId: j['product_id'] ?? 0,
    quantity: (j['quantity'] as num?)?.toDouble() ?? 0.0,
    warehouseName: j['warehouse_name'] ?? '',
    productName: j['product_name'] ?? '',
    sku: j['sku'] ?? '',
  );
}

class Product {
  final int id;
  final String sku;
  final String name, size, thickness, itemType, category;
  final int price, costPrice;
  final double quantity, stockQty;
  final bool allowDecimal;
  final String? barcode;
  final double taxRate;

  Product({
    required this.id,
    required this.sku,
    required this.name,
    required this.size,
    required this.thickness,
    required this.itemType,
    required this.category,
    required this.price,
    required this.costPrice,
    required this.quantity,
    required this.stockQty,
    this.allowDecimal = false,
    this.barcode,
    this.taxRate = 0,
  });

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        id: j['id'] ?? 0,
        sku: j['sku'] ?? '',
        name: j['name'] ?? '',
        size: j['size'] ?? '',
        thickness: j['thickness'] ?? '',
        itemType: j['item_type'] ?? '',
        category: j['category'] ?? '',
        price: j['price'] ?? 0,
        costPrice: j['cost_price'] ?? 0,
        quantity: _toDouble(j['quantity']),
        stockQty: _toDouble(j['stock_qty']),
        allowDecimal: j['allow_decimal'] ?? false,
        barcode: j['barcode'],
        taxRate: _toDouble(j['tax_rate']),
      );

  static double _toDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is int) return val.toDouble();
    if (val is double) return val;
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }

  String get title => [name, size].where((v) => v.trim().isNotEmpty).join(' ');

  String get fullDescription {
    final details = <String>[
      if (sku.trim().isNotEmpty) 'SKU: $sku',
      if (category.trim().isNotEmpty) 'Category: $category',
      if (itemType.trim().isNotEmpty) 'Type: $itemType',
      if (size.trim().isNotEmpty) 'Size: $size',
      if (thickness.trim().isNotEmpty) 'Thickness: $thickness',
    ];
    return details.isEmpty ? title : '$title\n${details.join(' | ')}';
  }

  String get compactDescription {
    final attrs = <String>[
      if (sku.trim().isNotEmpty) sku,
      if (category.trim().isNotEmpty) category,
      if (itemType.trim().isNotEmpty) itemType,
      if (size.trim().isNotEmpty) size,
      if (thickness.trim().isNotEmpty) thickness,
    ];
    return attrs.isEmpty ? title : '$title (${attrs.join(' / ')})';
  }

  String toCsvRow() {
    String esc(String s) => s.contains(',') ? '"$s"' : s;
    return '$id,${esc(sku)},${esc(name)},${esc(size)},${esc(thickness)},'
        '${esc(itemType)},${esc(category)},$price,$costPrice,$quantity,'
        '${esc(barcode ?? '')},$allowDecimal,$taxRate';
  }
}

class SaleItem {
  final int id, saleId, productId, unitPrice, costPrice, subtotal;
  final double qty;
  final String productDesc;

  SaleItem(
      {required this.id,
      required this.saleId,
      required this.productId,
      required this.productDesc,
      required this.qty,
      required this.unitPrice,
      required this.costPrice,
      required this.subtotal});

  int get profit => ((unitPrice - costPrice) * qty).round();

  factory SaleItem.fromJson(Map<String, dynamic> j) => SaleItem(
        id: j['id'] ?? 0,
        saleId: j['sale_id'] ?? 0,
        productId: j['product_id'] ?? 0,
        productDesc: j['product_desc'] ?? j['item_desc'] ?? '',
        qty: _toDouble(j['qty']),
        unitPrice: j['unit_price'] ?? 0,
        costPrice: j['cost_price'] ?? 0,
        subtotal: j['subtotal'] ?? 0,
      );

  static double _toDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is int) return val.toDouble();
    if (val is double) return val;
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }
}

class Sale {
  final int id, totalAmount, discountAmount, carriageCharge, finalTotal;
  final String date, customerPhone, status, paymentType;
  final int? customerId;
  final String? customerName;
  final int taxAmount;
  final List<SaleItem> items;

  Sale(
      {required this.id,
      required this.date,
      required this.customerPhone,
      required this.totalAmount,
      required this.discountAmount,
      required this.carriageCharge,
      required this.finalTotal,
      required this.status,
      required this.items,
      this.paymentType = 'Cash',
      this.customerId,
      this.customerName,
      this.taxAmount = 0});

  int get profit => items.fold(0, (s, i) => s + i.profit);

  double get discountRatio =>
      totalAmount > 0 ? (totalAmount - discountAmount) / totalAmount : 1.0;

  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
        id: j['id'] ?? 0,
        date: j['date'] ?? '',
        customerPhone: j['customer_phone'] ?? '',
        totalAmount: j['total_amount'] ?? 0,
        discountAmount: j['discount_amount'] ?? 0,
        carriageCharge: j['carriage_charge'] ?? 0,
        finalTotal: j['final_total'] ?? 0,
        status: j['status'] ?? 'Completed',
        paymentType: j['payment_type'] ?? 'Cash',
        customerId: j['customer_id'],
        customerName: j['customer_name'],
        taxAmount: j['tax_amount'] ?? 0,
        items: (j['items'] as List<dynamic>? ?? [])
            .map((i) => SaleItem.fromJson(i))
            .toList(),
      );
}

class PurchaseOrder {
  final int id, totalCost, paidAmount;
  final int? vendorId;
  final String date, supplier, details, status;
  final List<Map<String, dynamic>> items;

  PurchaseOrder(
      {required this.id,
      required this.date,
      required this.supplier,
      this.vendorId,
      required this.details,
      required this.totalCost,
      required this.paidAmount,
      required this.status,
      required this.items});

  int get remainingAmount => totalCost - paidAmount;

  factory PurchaseOrder.fromJson(Map<String, dynamic> j) => PurchaseOrder(
        id: j['id'] ?? 0,
        date: j['date'] ?? '',
        supplier: j['supplier'] ?? '',
        vendorId: j['vendor_id'],
        details: j['details'] ?? '',
        totalCost: j['total_cost'] ?? 0,
        paidAmount: j['paid_amount'] ?? 0,
        status: j['status'] ?? 'Pending',
        items: (j['items'] as List<dynamic>? ?? [])
            .map((i) => Map<String, dynamic>.from(i))
            .toList(),
      );
}

class Customer {
  final int id, creditLimit, balance;
  final String name, phone, address, city;

  Customer(
      {required this.id,
      required this.name,
      required this.phone,
      required this.address,
      required this.city,
      required this.creditLimit,
      required this.balance});

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        id: j['id'] ?? 0,
        name: j['name'] ?? '',
        phone: j['phone'] ?? '',
        address: j['address'] ?? '',
        city: j['city'] ?? '',
        creditLimit: j['credit_limit'] ?? 0,
        balance: j['balance'] ?? 0,
      );
}

class AppUser {
  final int id;
  final String name, username, role;
  final bool isActive;

  AppUser(
      {required this.id,
      required this.name,
      required this.username,
      required this.role,
      required this.isActive});

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] ?? 0,
        name: j['name'] ?? '',
        username: j['username'] ?? '',
        role: j['role'] ?? 'cashier',
        isActive: j['is_active'] ?? true,
      );

  String get roleLabel {
    switch (role) {
      case 'admin':
        return 'Administrator';
      case 'manager':
        return 'Manager';
      default:
        return 'Cashier';
    }
  }
}

class LedgerEntry {
  final int id, amount, runningBalance;
  final String date, description, entryType;

  LedgerEntry(
      {required this.id,
      required this.date,
      required this.description,
      required this.entryType,
      required this.amount,
      required this.runningBalance});

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
        id: j['id'] ?? 0,
        date: j['date'] ?? '',
        description: j['description'] ?? '',
        entryType: j['entry_type'] ?? j['type'] ?? 'sale',
        amount: j['amount'] ?? 0,
        runningBalance: j['running_balance'] ?? j['balance'] ?? 0,
      );
}

class SupplierPayment {
  final int id, amount, poId;
  final String date, supplier, method, notes;

  SupplierPayment(
      {required this.id,
      required this.date,
      required this.supplier,
      required this.method,
      required this.notes,
      required this.amount,
      required this.poId});

  factory SupplierPayment.fromJson(Map<String, dynamic> j) => SupplierPayment(
        id: j['id'] ?? 0,
        date: j['date'] ?? '',
        supplier: j['supplier'] ?? '',
        method: j['method'] ?? 'Cash',
        notes: j['notes'] ?? '',
        amount: j['amount'] ?? 0,
        poId: j['po_id'] ?? 0,
      );
}

class InventoryMovement {
  final int id;
  final String date, description, type;
  final double qtyChange, balanceAfter;
  final int? referenceId;

  InventoryMovement({
    required this.id,
    required this.date,
    required this.description,
    required this.type,
    required this.qtyChange,
    required this.balanceAfter,
    this.referenceId,
  });

  factory InventoryMovement.fromJson(Map<String, dynamic> j) =>
      InventoryMovement(
        id: j['id'] ?? 0,
        date: j['date'] ?? '',
        description: j['description'] ?? '',
        type: j['type'] ?? '',
        qtyChange: _toDouble(j['qty_change']),
        balanceAfter: _toDouble(j['balance_after']),
        referenceId: j['reference_id'],
      );

  static double _toDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is int) return val.toDouble();
    if (val is double) return val;
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }
}

class Vendor {
  final int id, openingBalance, balance;
  final String vendorCode, name, phone, address;

  Vendor({
    required this.id,
    required this.vendorCode,
    required this.name,
    required this.phone,
    required this.address,
    required this.openingBalance,
    required this.balance,
  });

  factory Vendor.fromJson(Map<String, dynamic> j) => Vendor(
        id: j['id'] ?? 0,
        vendorCode: j['vendor_code'] ?? '',
        name: j['name'] ?? '',
        phone: j['phone'] ?? '',
        address: j['address'] ?? '',
        openingBalance: j['opening_balance'] ?? 0,
        balance: j['balance'] ?? 0,
      );
}
