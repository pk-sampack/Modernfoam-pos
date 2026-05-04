// lib/models.dart

class Product {
  final int    id;
  final String name, size, thickness, itemType, category;
  final int    price, costPrice, quantity, stockQty;

  Product({
    required this.id, 
    required this.name, 
    required this.size,
    required this.thickness, 
    required this.itemType, 
    required this.category,
    required this.price, 
    required this.costPrice,
    required this.quantity, 
    required this.stockQty
  });

  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id:        j['id']         ?? 0,
    name:      j['name']       ?? '',
    size:      j['size']       ?? '',
    thickness: j['thickness']  ?? '',
    itemType:  j['item_type']  ?? '',
    category:  j['category']   ?? '',
    price:     j['price']      ?? 0,
    costPrice: j['cost_price'] ?? 0,
    quantity:  j['quantity']   ?? 0,
    stockQty:  j['stock_qty']  ?? 0,
  );

  /// Convert to CSV row
  String toCsvRow() {
    String esc(String s) => s.contains(',') ? '"$s"' : s;
    return '$id,${esc(name)},${esc(size)},${esc(thickness)},'
        '${esc(itemType)},${esc(category)},$price,$costPrice,$quantity';
  }
}

class SaleItem {
  final int    id, saleId, productId, qty, unitPrice, costPrice, subtotal;
  final String productDesc;
  
  SaleItem({
    required this.id, 
    required this.saleId, 
    required this.productId,
    required this.productDesc, 
    required this.qty, 
    required this.unitPrice,
    required this.costPrice, 
    required this.subtotal
  });
  
  int get profit => (unitPrice - costPrice) * qty;
  
  factory SaleItem.fromJson(Map<String, dynamic> j) => SaleItem(
    id:          j['id']           ?? 0,
    saleId:      j['sale_id']      ?? 0,
    productId:   j['product_id']   ?? 0,
    productDesc: j['product_desc'] ?? j['item_desc'] ?? '',
    qty:         j['qty']          ?? 0,
    unitPrice:   j['unit_price']   ?? 0,
    costPrice:   j['cost_price']   ?? 0,
    subtotal:    j['subtotal']     ?? 0,
  );
}

class Sale {
  final int            id, totalAmount, discountAmount, carriageCharge, finalTotal;
  final String         date, customerPhone, status;
  final List<SaleItem> items;
  
  Sale({
    required this.id, 
    required this.date, 
    required this.customerPhone,
    required this.totalAmount, 
    required this.discountAmount,
    required this.carriageCharge, 
    required this.finalTotal,
    required this.status, 
    required this.items
  });
  
  int get profit => items.fold(0, (s, i) => s + i.profit);
  
  double get discountRatio =>
      totalAmount > 0 ? (totalAmount - discountAmount) / totalAmount : 1.0;
      
  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
    id:             j['id']              ?? 0,
    date:           j['date']            ?? '',
    customerPhone:  j['customer_phone']  ?? '',
    totalAmount:    j['total_amount']    ?? 0,
    discountAmount: j['discount_amount'] ?? 0,
    carriageCharge: j['carriage_charge'] ?? 0,
    finalTotal:     j['final_total']     ?? 0,
    status:         j['status']          ?? 'Completed',
    items: (j['items'] as List<dynamic>? ?? [])
        .map((i) => SaleItem.fromJson(i)).toList(),
  );
}

class PurchaseOrder {
  final int    id, totalCost;
  final String date, supplier, details, status;
  final List<Map<String, dynamic>> items;
  
  PurchaseOrder({
    required this.id, 
    required this.date, 
    required this.supplier,
    required this.details, 
    required this.totalCost,
    required this.status, 
    required this.items
  });
  
  factory PurchaseOrder.fromJson(Map<String, dynamic> j) => PurchaseOrder(
    id:        j['id']          ?? 0,
    date:      j['date']        ?? '',
    supplier:  j['supplier']    ?? '',
    details:   j['details']     ?? '',
    totalCost: j['total_cost']  ?? 0,
    status:    j['status']      ?? 'Pending',
    items: (j['items'] as List<dynamic>? ?? [])
        .map((i) => Map<String, dynamic>.from(i)).toList(),
  );
}