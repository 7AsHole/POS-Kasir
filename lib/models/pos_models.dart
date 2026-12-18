import 'menu_item.dart';

class StaffProfile {
  const StaffProfile({
    required this.id,
    required this.username,
    required this.name,
    required this.role,
    required this.isActive,
  });

  factory StaffProfile.fromMap(Map<String, dynamic> map) => StaffProfile(
    id: map['id'] as String? ?? '',
    username: map['username'] as String? ?? '',
    name: map['nama'] as String? ?? '',
    role: map['role'] as String? ?? 'kasir',
    isActive: map['is_active'] as bool? ?? false,
  );

  final String id;
  final String username;
  final String name;
  final String role;
  final bool isActive;
}

class CustomerItem {
  const CustomerItem({required this.id, required this.name});

  factory CustomerItem.fromMap(Map<String, dynamic> map) => CustomerItem(
    id: (map['id'] as num).toInt(),
    name: map['nama'] as String? ?? '',
  );

  final int id;
  final String name;
}

class OrderLine {
  OrderLine(this.menu, this.qty, {this.note = '', this.type = 'dine_in'});
  MenuItem menu;
  int qty;
  String note;
  String type;
}

class SaleItem {
  const SaleItem({
    required this.name,
    required this.unitPrice,
    required this.quantity,
    required this.note,
    required this.type,
  });

  factory SaleItem.fromMap(Map<String, dynamic> map) => SaleItem(
    name: map['nama_menu_snapshot'] as String? ?? '',
    unitPrice: (map['harga_snapshot'] as num?)?.toInt() ?? 0,
    quantity: (map['qty'] as num?)?.toInt() ?? 0,
    note: map['note'] as String? ?? '',
    type: map['tipe_pesanan'] as String? ?? 'dine_in',
  );

  final String name;
  final int unitPrice;
  final int quantity;
  final String note;
  final String type;
}

class Sale {
  Sale(
    this.number,
    this.customer,
    this.total,
    this.method, {
    this.id,
    this.shiftId,
    this.cashierName = '',
    required this.requestId,
    required this.items,
    required this.cashReceived,
    this.changeAmount = 0,
    this.createdAt,
    this.voided = false,
    this.voidReason,
  });

  factory Sale.fromMap(Map<String, dynamic> map) {
    final rawItems =
        (map['items'] as List<dynamic>?) ??
        (map['transaksi_detail'] as List<dynamic>?) ??
        const [];
    final customerData = map['customer'] as Map<String, dynamic>?;
    final cashierData = map['kasir'] as Map<String, dynamic>?;
    final status = map['status'] as String? ?? 'selesai';

    return Sale(
      (map['no_antrian'] as num?)?.toInt() ?? 0,
      customerData?['nama'] as String? ?? 'Tanpa nama',
      (map['total'] as num?)?.toInt() ?? 0,
      map['metode'] as String? ?? 'cash',
      id: (map['id'] as num?)?.toInt(),
      shiftId: (map['shift_id'] as num?)?.toInt(),
      cashierName: cashierData?['nama'] as String? ?? '',
      requestId: map['request_id'] as String? ?? '',
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(SaleItem.fromMap)
          .toList(growable: false),
      cashReceived: (map['uang_diterima'] as num?)?.toInt() ?? 0,
      changeAmount: (map['kembalian'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(map['dibuat_pada'] as String? ?? '')
          ?.toLocal(),
      voided: status == 'void',
      voidReason: map['alasan_void'] as String?,
    );
  }

  final int? id;
  final int? shiftId;
  final int number;
  final String customer;
  final String cashierName;
  final int total;
  final String method;
  final String requestId;
  final List<SaleItem> items;
  final int cashReceived;
  final int changeAmount;
  final DateTime? createdAt;
  bool voided;
  String? voidReason;
}

class CashAdjustment {
  const CashAdjustment({
    this.id,
    required this.amount,
    required this.reason,
    required this.createdAt,
  });

  factory CashAdjustment.fromMap(Map<String, dynamic> map) => CashAdjustment(
    id: (map['id'] as num?)?.toInt(),
    amount: (map['nominal'] as num?)?.toInt() ?? 0,
    reason: map['alasan'] as String? ?? '',
    createdAt:
        DateTime.tryParse(map['dibuat_pada'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
  );

  final int? id;
  final int amount;
  final String reason;
  final DateTime createdAt;
}

class ShiftData {
  const ShiftData({
    required this.id,
    required this.cashierId,
    required this.status,
    required this.openingCash,
    required this.lastQueue,
    this.expectedCash,
    this.physicalCash,
    this.difference,
    required this.openedAt,
    this.closedAt,
  });

  factory ShiftData.fromMap(Map<String, dynamic> map) => ShiftData(
    id: (map['id'] as num).toInt(),
    cashierId: map['kasir_id'] as String? ?? '',
    status: map['status'] as String? ?? 'open',
    openingCash: (map['modal_awal'] as num?)?.toInt() ?? 0,
    lastQueue: (map['antrian_terakhir'] as num?)?.toInt() ?? 0,
    expectedCash: (map['cash_seharusnya'] as num?)?.toInt(),
    physicalCash: (map['uang_fisik'] as num?)?.toInt(),
    difference: (map['selisih'] as num?)?.toInt(),
    openedAt:
        DateTime.tryParse(map['dibuka_pada'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
    closedAt: DateTime.tryParse(map['ditutup_pada'] as String? ?? '')
        ?.toLocal(),
  );

  final int id;
  final String cashierId;
  final String status;
  final int openingCash;
  final int lastQueue;
  final int? expectedCash;
  final int? physicalCash;
  final int? difference;
  final DateTime openedAt;
  final DateTime? closedAt;
}

class OpenShiftState {
  const OpenShiftState({
    required this.shift,
    required this.sales,
    required this.adjustments,
  });

  final ShiftData shift;
  final List<Sale> sales;
  final List<CashAdjustment> adjustments;
}

class AdminShiftSummary {
  const AdminShiftSummary({
    required this.id,
    required this.cashier,
    required this.status,
    required this.openingCash,
    required this.cashAdded,
    required this.expectedCash,
    required this.physicalCash,
    required this.difference,
  });

  final int id;
  final String cashier;
  final String status;
  final int openingCash;
  final int cashAdded;
  final int expectedCash;
  final int? physicalCash;
  final int? difference;
}

class AdminReportData {
  const AdminReportData({
    required this.revenue,
    required this.transactionCount,
    required this.cashTotal,
    required this.qrisTotal,
    required this.shifts,
    required this.transactions,
  });

  final int revenue;
  final int transactionCount;
  final int cashTotal;
  final int qrisTotal;
  final List<AdminShiftSummary> shifts;
  final List<Sale> transactions;
}
