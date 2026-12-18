import 'dart:math' as math;

import 'package:pos_kasir_stevanfleming/admin/admin_pages.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models/menu_item.dart';

const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://kszzrnnmprfexsgjrblh.supabase.co',
);
const supabasePublishableKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
);

String get supabaseProjectUrl {
  final uri = Uri.parse(supabaseUrl);
  var path = uri.path;
  if (path.endsWith('/rest/v1/')) {
    path = path.substring(0, path.length - '/rest/v1/'.length);
  } else if (path.endsWith('/rest/v1')) {
    path = path.substring(0, path.length - '/rest/v1'.length);
  }
  if (path == '/') path = '';
  return uri.replace(path: path, query: null, fragment: null).toString();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabasePublishableKey.isNotEmpty) {
    await Supabase.initialize(
      url: supabaseProjectUrl,
      publishableKey: supabasePublishableKey,
    );
  }
  runApp(const PosKasirApp());
}

const blue = Color(0xFF8CB9E8);
const blueDark = Color(0xFF4E83B5);
const bluePale = Color(0xFFEAF3FC);
const ink = Color(0xFF263445);
const muted = Color(0xFF758395);
const line = Color(0xFFE2E8EF);

String _newRequestId() {
  final random = math.Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}

String _paymentLabel(String value) => value == 'qris' ? 'QRIS' : 'Cash';
String _orderTypeLabel(String value) =>
    value == 'takeaway' ? 'Takeaway' : 'Dine In';

class PosKasirApp extends StatelessWidget {
  const PosKasirApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'POS Kasir',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: Colors.white,
      colorScheme: ColorScheme.fromSeed(seedColor: blue)
          .copyWith(primary: blueDark, surface: Colors.white),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: blueDark, width: 1.5),
        ),
      ),
    ),
    home: const PosShell(),
  );
}

class OrderLine {
  OrderLine(this.menu, this.qty, {this.note = '', this.type = 'dine_in'});
  final MenuItem menu;
  int qty;
  String note;
  String type;
}

class Sale {
  Sale(
    this.number,
    this.customer,
    this.total,
    this.method, {
    required this.requestId,
    required this.items,
    required this.cashReceived,
    this.voided = false,
  });
  final int number;
  final String customer;
  final int total;
  final String method;
  final String requestId;
  final List<SaleItem> items;
  final int cashReceived;
  bool voided;
}

class SaleItem {
  const SaleItem({
    required this.name,
    required this.unitPrice,
    required this.quantity,
    required this.note,
    required this.type,
  });

  final String name;
  final int unitPrice;
  final int quantity;
  final String note;
  final String type;
}

class CashAdjustment {
  const CashAdjustment({
    required this.amount,
    required this.reason,
    required this.createdAt,
  });

  final int amount;
  final String reason;
  final DateTime createdAt;
}

class ShiftRecord {
  ShiftRecord({
    required this.cashier,
    required this.openingCash,
    required this.physicalCash,
    required this.cashAdded,
    required this.cashAdjustments,
    required this.sales,
    required this.closedAt,
  });

  final String cashier;
  final int openingCash;
  final int physicalCash;
  final int cashAdded;
  final List<CashAdjustment> cashAdjustments;
  final List<Sale> sales;
  final DateTime closedAt;
  int get cashSales => sales
      .where((sale) => !sale.voided && sale.method == 'cash')
      .fold(0, (sum, sale) => sum + sale.total);
  int get qrisSales => sales
      .where((sale) => !sale.voided && sale.method == 'qris')
      .fold(0, (sum, sale) => sum + sale.total);
}

enum PosPage {
  login,
  openShift,
  dashboard,
  history,
  detail,
  success,
  closeShift,
  settings,
  admin,
}

class PosShell extends StatefulWidget {
  const PosShell({super.key});
  @override
  State<PosShell> createState() => _PosShellState();
}

class _PosShellState extends State<PosShell> {
  PosPage page = PosPage.login;
  bool isAdmin = false;
  String staffName = 'Kasir 1';
  String customer = '';
  String paymentMethod = 'cash';
  String selectedType = 'dine_in';
  String? pendingRequestId;
  int queue = 1;
  int cashReceived = 0;
  int openingCash = 0;
  int cashAdded = 0;
  int selectedSale = 0;
  String menuSearch = '';
  String saleFilter = '';
  final username = TextEditingController();
  final password = TextEditingController();
  final openingController = TextEditingController();
  final physicalController = TextEditingController();
  final cashController = TextEditingController();
  final cashAdjustmentController = TextEditingController();
  final cashAdjustmentReasonController = TextEditingController();
  final customerController = TextEditingController();
  final noteController = TextEditingController();
  final menus = <MenuItem>[
    MenuItem('Nasi Goreng', 25000),
    MenuItem('Mie Goreng', 22000),
    MenuItem('Ayam Geprek', 28000),
    MenuItem('Es Teh Manis', 7000),
    MenuItem('Kopi Susu', 18000),
    MenuItem('Air Mineral', 6000),
  ];
  final order = <OrderLine>[];
  final sales = <Sale>[];
  final closedShifts = <ShiftRecord>[];
  final cashAdjustments = <CashAdjustment>[];
  final customers = <String>['Andi Dermawan', 'Budi Santoso'];
  final cashiers = <Map<String, String>>[
    {'name': 'Kasir 1', 'username': 'kasir1', 'status': 'Aktif'},
    {'name': 'Kasir 2', 'username': 'kasir2', 'status': 'Aktif'},
  ];

  int get total =>
      order.fold(0, (sum, line) => sum + line.menu.price * line.qty);
  int get itemCount => order.fold(0, (sum, line) => sum + line.qty);
  int get cashSales => sales
      .where((sale) => !sale.voided && sale.method == 'cash')
      .fold(0, (sum, sale) => sum + sale.total);
  int get qrisSales => sales
      .where((sale) => !sale.voided && sale.method == 'qris')
      .fold(0, (sum, sale) => sum + sale.total);
  int get cashExpected => openingCash + cashSales + cashAdded;
  Iterable<Sale> get allSales => [
    ...closedShifts.expand((shift) => shift.sales),
    ...sales,
  ];
  int get allCashSales => allSales
      .where((sale) => !sale.voided && sale.method == 'cash')
      .fold(0, (sum, sale) => sum + sale.total);
  int get allQrisSales => allSales
      .where((sale) => !sale.voided && sale.method == 'qris')
      .fold(0, (sum, sale) => sum + sale.total);
  String money(int value) =>
      'Rp ${value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';
  String get today =>
      '${DateTime.now().day.toString().padLeft(2, '0')}/${DateTime.now().month.toString().padLeft(2, '0')}/${DateTime.now().year}';

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    openingController.dispose();
    physicalController.dispose();
    cashController.dispose();
    cashAdjustmentController.dispose();
    cashAdjustmentReasonController.dispose();
    customerController.dispose();
    noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    switch (page) {
      case PosPage.login:
        return _login();
      case PosPage.openShift:
        return _openShift();
      case PosPage.dashboard:
        return _workspace(body: _dashboard(), active: 0);
      case PosPage.history:
        return _workspace(body: _history(), active: 1);
      case PosPage.detail:
        return _detail();
      case PosPage.success:
        return _success();
      case PosPage.closeShift:
        return _closeShift();
      case PosPage.settings:
        return _settings();
      case PosPage.admin:
        return _adminPages();
    }
  }

  Widget _login() => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 410),
        child: Container(
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Row(
                children: [
                  Icon(Icons.storefront_rounded, color: blueDark),
                  SizedBox(width: 9),
                  Text(
                    'Masuk ke POS Kasir',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              _field('Username', username, hint: 'username'),
              const SizedBox(height: 13),
              _field('Password', password, hint: '••••••••', obscure: true),
              const SizedBox(height: 20),
              _primaryButton('Login', Icons.login_rounded, () {
                setState(() {
                  isAdmin = username.text.trim().toLowerCase() == 'admin';
                  staffName = isAdmin ? 'Nama Admin' : 'Kasir 1';
                  page = isAdmin ? PosPage.admin : PosPage.openShift;
                });
              }),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _openShift() => Scaffold(
    body: _centerCard(
      width: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Buka shift',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Masukkan modal awal uang tunai di laci.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 20),
          _field(
            'Modal awal (cash di kasir)',
            openingController,
            hint: 'Rp 0',
            number: true,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              OutlinedButton(
                onPressed: () => setState(() => page = PosPage.login),
                child: const Text('Logout'),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () {
                  openingCash =
                      int.tryParse(
                        openingController.text.replaceAll('.', ''),
                      ) ??
                      0;
                  cashAdded = 0;
                  cashAdjustments.clear();
                  setState(() => page = PosPage.dashboard);
                },
                child: const Text('Buka shift'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _workspace({required Widget body, required int active}) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          _cashierHeader(),
          Expanded(
            child: Row(
              children: [
                _navRail(active: active),
                Expanded(child: body),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _cashierHeader() => Container(
    height: 62,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        const Text(
          'POS Kasir',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        const Spacer(),
        Text(
          '$staffName  ·  $today  ·  Antrian $queue',
          style: const TextStyle(color: muted),
        ),
        const SizedBox(width: 18),
        OutlinedButton.icon(
          onPressed: _chooseCustomer,
          icon: const Icon(Icons.person_outline, size: 17),
          label: Text(customer.isEmpty ? 'Nama customer' : customer),
        ),
        const SizedBox(width: 9),
        OutlinedButton.icon(
          onPressed: () => setState(() => page = PosPage.settings),
          icon: const Icon(Icons.settings_outlined, size: 17),
          label: const Text('Setting'),
        ),
      ],
    ),
  );

  Widget _navRail({required int active}) => Container(
    width: 138,
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(right: BorderSide(color: line)),
    ),
    child: Column(
      children: [
        _navButton(
          'Transaksi',
          Icons.point_of_sale_outlined,
          0,
          active,
          () => setState(() => page = PosPage.dashboard),
        ),
        _navButton(
          'Hasil transaksi',
          Icons.receipt_long_outlined,
          1,
          active,
          () => setState(() => page = PosPage.history),
        ),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.all(10),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _requestCloseShift,
              icon: const Icon(Icons.lock_outline, size: 16),
              label: const Text('Tutup Shift'),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _navButton(
    String label,
    IconData icon,
    int index,
    int active,
    VoidCallback onPressed,
  ) => InkWell(
    onTap: onPressed,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      color: active == index ? bluePale : Colors.white,
      child: Row(
        children: [
          Icon(icon, size: 19, color: active == index ? blueDark : muted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active == index ? FontWeight.w700 : FontWeight.w500,
                color: active == index ? blueDark : ink,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _dashboard() => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 760;
      final menuPanel = _menuPicker(compact);
      final orderPanel = _orderPanel(compact);
      return compact
          ? Column(
              children: [
                Expanded(flex: 5, child: menuPanel),
                Expanded(flex: 4, child: orderPanel),
              ],
            )
          : Row(
              children: [
                Expanded(flex: 6, child: menuPanel),
                Expanded(flex: 4, child: orderPanel),
              ],
            );
    },
  );

  Widget _menuPicker(bool compact) {
    final activeMenus = menus
        .where(
          (menu) =>
              menu.active &&
              menu.name.toLowerCase().contains(menuSearch.toLowerCase()),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pilih menu',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: TextField(
              onChanged: (value) => setState(() => menuSearch = value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Cari menu',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: compact ? 3 : 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: compact ? 1.75 : 2.15,
              ),
              itemCount: activeMenus.length,
              itemBuilder: (context, index) {
                final menu = activeMenus[index];
                return OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.all(12),
                    side: const BorderSide(color: line),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => _editMenuItem(menu),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        menu.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        money(menu.price),
                        style: const TextStyle(color: blueDark, fontSize: 12),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderPanel(bool compact) => Container(
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(color: line)),
    ),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Keranjang',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                ),
              ),
              Text('$itemCount item', style: const TextStyle(color: muted)),
              IconButton(
                onPressed: order.isEmpty
                    ? null
                    : () => setState(() {
                        order.clear();
                        pendingRequestId = null;
                      }),
                tooltip: 'Kosongkan',
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: order.isEmpty
              ? const Center(
                  child: Text(
                    'Pilih menu untuk menambah pesanan',
                    style: TextStyle(color: muted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 8,
                  ),
                  itemCount: order.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) => _orderLine(index),
                ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: line)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Text(
                    'Total',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    money(total),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: order.isEmpty ? null : _paymentDialog,
                  child: Text('Bayar · ${money(total)}'),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _orderLine(int index) {
    final entry = order[index];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => _editOrderLine(entry),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.menu.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${money(entry.menu.price)}${entry.note.isEmpty ? '' : ' · ${entry.note}'} · ${_orderTypeLabel(entry.type)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              pendingRequestId = null;
              entry.qty--;
              if (entry.qty == 0) order.remove(entry);
            }),
            icon: const Icon(Icons.remove_circle_outline, size: 19),
          ),
          Text(
            '${entry.qty}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              pendingRequestId = null;
              entry.qty++;
            }),
            icon: const Icon(
              Icons.add_circle_outline,
              size: 19,
              color: blueDark,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              pendingRequestId = null;
              order.remove(entry);
            }),
            icon: const Icon(Icons.close, size: 17),
          ),
        ],
      ),
    );
  }

  Future<void> _editMenuItem(MenuItem menu) async {
    int qty = 1;
    String type = 'dine_in';
    noteController.clear();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text('${menu.name} · ${money(menu.price)}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Jumlah'),
                    const Spacer(),
                    IconButton(
                      onPressed: qty > 1 ? () => update(() => qty--) : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('$qty'),
                    IconButton(
                      onPressed: () => update(() => qty++),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
                _field('Note', noteController, hint: 'Opsional'),
                const SizedBox(height: 14),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'dine_in', label: Text('Dine In')),
                    ButtonSegment(value: 'takeaway', label: Text('Takeaway')),
                  ],
                  selected: {type},
                  onSelectionChanged: (value) =>
                      update(() => type = value.first),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () {
                setState(() {
                  pendingRequestId = null;
                  final existing = order
                      .where(
                        (line) =>
                            line.menu == menu &&
                            line.note == noteController.text.trim() &&
                            line.type == type,
                      )
                      .firstOrNull;
                  if (existing == null) {
                    order.add(
                      OrderLine(
                        menu,
                        qty,
                        note: noteController.text.trim(),
                        type: type,
                      ),
                    );
                  } else {
                    existing.qty += qty;
                  }
                });
                Navigator.pop(dialogContext);
              },
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editOrderLine(OrderLine entry) async {
    var quantity = entry.qty;
    var type = entry.type;
    noteController.text = entry.note;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text('Edit pesanan · ${entry.menu.name}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Jumlah'),
                    const Spacer(),
                    IconButton(
                      onPressed: quantity > 1
                          ? () => update(() => quantity--)
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('$quantity'),
                    IconButton(
                      onPressed: () => update(() => quantity++),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'dine_in', label: Text('Dine In')),
                    ButtonSegment(value: 'takeaway', label: Text('Takeaway')),
                  ],
                  selected: {type},
                  onSelectionChanged: (selected) =>
                      update(() => type = selected.first),
                ),
                const SizedBox(height: 14),
                _field('Note', noteController, hint: 'Opsional'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  pendingRequestId = null;
                  order.remove(entry);
                });
                Navigator.pop(dialogContext);
              },
              child: const Text('Hapus menu'),
            ),
            FilledButton(
              onPressed: () {
                setState(() {
                  pendingRequestId = null;
                  entry.qty = quantity;
                  entry.type = type;
                  entry.note = noteController.text.trim();
                });
                Navigator.pop(dialogContext);
              },
              child: const Text('Simpan perubahan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseCustomer() async {
    customerController.clear();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final matches = customers
              .where(
                (name) => name.toLowerCase().contains(
                  customerController.text.toLowerCase(),
                ),
              )
              .toList();
          return AlertDialog(
            backgroundColor: Colors.white,
            title: const Text('Pilih customer'),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: customerController,
                    onChanged: (_) => update(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Cari / nama baru',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 150,
                    child: ListView(
                      children: [
                        for (final name in matches)
                          ListTile(
                            title: Text(name),
                            onTap: () {
                              setState(() => customer = name);
                              Navigator.pop(dialogContext);
                            },
                          ),
                      ],
                    ),
                  ),
                  if (customerController.text.trim().isNotEmpty)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final name = _titleCase(
                            customerController.text.trim(),
                          );
                          if (!customers.any(
                            (entry) =>
                                entry.toLowerCase() == name.toLowerCase(),
                          )) {
                            customers.add(name);
                          }
                          setState(() => customer = name);
                          Navigator.pop(dialogContext);
                        },
                        icon: const Icon(Icons.add),
                        label: Text(
                          'Tambah “${customerController.text.trim()}”',
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Tutup'),
              ),
              FilledButton.tonal(
                onPressed: () {
                  setState(() => customer = '');
                  Navigator.pop(dialogContext);
                },
                child: const Text('Tanpa nama'),
              ),
            ],
          );
        },
      ),
    );
  }

  String _titleCase(String value) => value
      .split(RegExp(r'\s+'))
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
      )
      .join(' ');

  Future<void> _paymentDialog() async {
    paymentMethod = 'cash';
    cashController.clear();
    cashReceived = 0;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final change =
              (int.tryParse(cashController.text.replaceAll('.', '')) ?? 0) -
              total;
          return AlertDialog(
            backgroundColor: Colors.white,
            title: const Text('Pembayaran'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _summaryRow(
                    'Customer',
                    customer.isEmpty ? 'Tanpa nama' : customer,
                  ),
                  for (final entry in order)
                    _summaryRow(
                      '${entry.menu.name} × ${entry.qty}',
                      money(entry.menu.price * entry.qty),
                    ),
                  const Divider(),
                  _summaryRow('Total', money(total), bold: true),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'cash',
                        label: Text('Cash'),
                        icon: Icon(Icons.payments_outlined),
                      ),
                      ButtonSegment(
                        value: 'qris',
                        label: Text('QRIS'),
                        icon: Icon(Icons.qr_code_2),
                      ),
                    ],
                    selected: {paymentMethod},
                    onSelectionChanged: (value) =>
                        update(() => paymentMethod = value.first),
                  ),
                  if (paymentMethod == 'cash') ...[
                    const SizedBox(height: 12),
                    _field(
                      'Jumlah cash',
                      cashController,
                      hint: 'Rp',
                      number: true,
                      onChanged: (_) => update(() {}),
                    ),
                    const SizedBox(height: 8),
                    _summaryRow(
                      'Kembalian',
                      money(change > 0 ? change : 0),
                      bold: true,
                    ),
                    if (change < 0 && cashController.text.isNotEmpty)
                      const Text(
                        'Uang diterima kurang dari total.',
                        style: TextStyle(color: Colors.red, fontSize: 12),
                      ),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: Text(
                        'Konfirmasi pembayaran QRIS secara manual sebelum menekan Bayar.',
                        style: TextStyle(color: muted),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: paymentMethod == 'cash' && change < 0
                    ? null
                    : () {
                        final requestId = pendingRequestId ??= _newRequestId();
                        cashReceived = paymentMethod == 'cash'
                            ? int.tryParse(
                                    cashController.text.replaceAll('.', ''),
                                  ) ??
                                  total
                            : total;
                        sales.add(
                          Sale(
                            queue,
                            customer.isEmpty ? 'Tanpa nama' : customer,
                            total,
                            paymentMethod,
                            requestId: requestId,
                            items: order
                                .map(
                                  (line) => SaleItem(
                                    name: line.menu.name,
                                    unitPrice: line.menu.price,
                                    quantity: line.qty,
                                    note: line.note,
                                    type: line.type,
                                  ),
                                )
                                .toList(growable: false),
                            cashReceived: paymentMethod == 'cash'
                                ? (int.tryParse(
                                        cashController.text.replaceAll('.', ''),
                                      ) ??
                                      total)
                                : total,
                          ),
                        );
                        queue++;
                        order.clear();
                        pendingRequestId = null;
                        setState(() => page = PosPage.success);
                        Navigator.pop(dialogContext);
                      },
                child: const Text('Bayar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _success() => Scaffold(
    body: Center(
      child: _centerCard(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.check_circle, color: Color(0xFF60A982)),
                SizedBox(width: 9),
                Text(
                  'Transaksi berhasil',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _summaryRow('No. antrian', 'No ${queue - 1}'),
            _summaryRow(
              'Total',
              money(sales.isEmpty ? 0 : sales.last.total),
              bold: true,
            ),
            _summaryRow(
              'Kembalian',
              money(
                paymentMethod == 'cash'
                    ? (cashReceived - (sales.isEmpty ? 0 : sales.last.total))
                    : 0,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _printKitchen,
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Cetak Dapur'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _printReceipt,
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Cetak Nota'),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => setState(() {
                    customer = '';
                    page = PosPage.dashboard;
                  }),
                  child: const Text('Home'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Sale? get _saleForPrint {
    if (page == PosPage.detail && sales.isNotEmpty) {
      return sales[selectedSale.clamp(0, sales.length - 1)];
    }
    return sales.isEmpty ? null : sales.last;
  }

  void _printKitchen() {
    final sale = _saleForPrint;
    if (sale == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('Cetak dapur · Antrian ${sale.number}'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Customer: ${sale.customer}'),
              Text('Waktu: $today'),
              const Divider(),
              for (final item in sale.items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text(
                    '${item.quantity} × ${item.name} · ${_orderTypeLabel(item.type)}'
                    '${item.note.isEmpty ? '' : '\n  Note: ${item.note}'}',
                  ),
                ),
              const Divider(),
              const Text(
                'Preview dapur tanpa harga. Hubungkan printer Bluetooth untuk mencetak.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  void _printReceipt() {
    final sale = _saleForPrint;
    if (sale == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Preview nota'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Nama dan alamat toko'),
              Text('No. antrian: ${sale.number}  ·  ID: POS-${sale.number}'),
              Text('Kasir: $staffName  ·  Customer: ${sale.customer}'),
              Text('Waktu: $today'),
              const Divider(),
              for (final item in sale.items)
                _summaryRow(
                  '${item.name} × ${item.quantity}',
                  money(item.unitPrice * item.quantity),
                ),
              const Divider(),
              _summaryRow('Total', money(sale.total), bold: true),
              _summaryRow('Metode', _paymentLabel(sale.method)),
              if (sale.method == 'cash') ...[
                _summaryRow('Uang diterima', money(sale.cashReceived)),
                _summaryRow('Kembalian', money(sale.cashReceived - sale.total)),
              ],
              const SizedBox(height: 8),
              const Text(
                'Preview nota. Transaksi tetap tersimpan bila pencetakan gagal.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  Widget _history() => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Hasil transaksi',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
            ),
            Text('Tanggal  $today', style: const TextStyle(color: muted)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  _summaryRow('Cash', money(cashSales)),
                  _summaryRow('QRIS', money(qrisSales)),
                  _summaryRow(
                    'Total pendapatan',
                    money(cashSales + qrisSales),
                    bold: true,
                  ),
                  _summaryRow('Cash di kasir awal', money(openingCash)),
                  _summaryRow('Tambahan cash', money(cashAdded)),
                  _summaryRow('Cash seharusnya', money(cashExpected)),
                ],
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: 220,
              child: TextField(
                onChanged: (value) => setState(() => saleFilter = value),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Cari customer / antrian',
                ),
              ),
            ),
          ],
        ),
        const Divider(height: 22),
        Expanded(
          child: ListView.separated(
            itemCount: sales.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final sale = sales[sales.length - index - 1];
              if (saleFilter.isNotEmpty &&
                  !sale.customer.toLowerCase().contains(
                    saleFilter.toLowerCase(),
                  ) &&
                  !sale.number.toString().contains(saleFilter)) {
                return const SizedBox.shrink();
              }
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: bluePale,
                  child: Text(
                    '${sale.number}',
                    style: const TextStyle(color: blueDark),
                  ),
                ),
                title: Text(
                  'No ${sale.number}  ·  ${sale.customer}${sale.voided ? '  ·  VOID' : ''}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: sale.voided ? muted : ink,
                  ),
                ),
                subtitle: Text('${_paymentLabel(sale.method)}  ·  $today'),
                trailing: Text(
                  money(sale.total),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => setState(() {
                  selectedSale = sales.indexOf(sale);
                  page = PosPage.detail;
                }),
              );
            },
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _requestCloseShift,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Tutup Shift'),
          ),
        ),
      ],
    ),
  );

  Widget _detail() {
    final sale = sales.isEmpty
        ? Sale(
            1,
            'Customer',
            0,
            'cash',
            requestId: _newRequestId(),
            items: const [],
            cashReceived: 0,
          )
        : sales[selectedSale.clamp(0, sales.length - 1)];
    return Scaffold(
      body: Center(
        child: _centerCard(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'No antrian ${sale.number} · ${sale.customer}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 18),
              for (final item in sale.items)
                _summaryRow(
                  '${item.name} × ${item.quantity}'
                  '${item.note.isEmpty ? '' : ' · ${item.note}'}',
                  money(item.unitPrice * item.quantity),
                ),
              _summaryRow('Pembayaran', _paymentLabel(sale.method)),
              _summaryRow('Total', money(sale.total), bold: true),
              const SizedBox(height: 20),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: () => setState(() => page = PosPage.history),
                    child: const Text('Back'),
                  ),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: sale.voided ? null : _voidSale,
                    child: const Text('Void'),
                  ),
                  const SizedBox(width: 9),
                  FilledButton.icon(
                    onPressed: _printReceipt,
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Cetak ulang'),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              const Text(
                'Void meminta alasan, hanya selama shift open.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _voidSale() async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Void transaksi'),
        content: _field('Alasan void', reason, hint: 'Wajib diisi'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, reason.text.trim().isNotEmpty),
            child: const Text('Konfirmasi void'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        sales[selectedSale].voided = true;
        page = PosPage.history;
      });
    }
  }

  void _requestCloseShift() {
    physicalController.clear();
    setState(() => page = PosPage.closeShift);
  }

  Future<void> _addCashDialog() async {
    cashAdjustmentController.clear();
    cashAdjustmentReasonController.clear();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Tambah cash ke laci'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _field(
                'Jumlah cash',
                cashAdjustmentController,
                hint: 'Rp',
                number: true,
              ),
              const SizedBox(height: 12),
              _field(
                'Alasan',
                cashAdjustmentReasonController,
                hint: 'Contoh: tambah uang kecil',
              ),
              const SizedBox(height: 12),
              const Text(
                'Cash seharusnya shift akan bertambah sebesar nominal ini. '
                'Pencatatan ini masih sementara karena SQL belum memiliki '
                'tabel atau RPC untuk mutasi kas.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              final amount = int.tryParse(
                cashAdjustmentController.text.replaceAll('.', ''),
              );
              final reason = cashAdjustmentReasonController.text.trim();
              if (amount == null || amount <= 0 || reason.isEmpty) {
                _message('Masukkan nominal positif dan alasan penambahan.');
                return;
              }
              setState(() {
                cashAdded += amount;
                cashAdjustments.add(
                  CashAdjustment(
                    amount: amount,
                    reason: reason,
                    createdAt: DateTime.now(),
                  ),
                );
              });
              Navigator.pop(dialogContext);
              _message('Tambahan cash ${money(amount)} dicatat.');
            },
            child: const Text('Tambah cash'),
          ),
        ],
      ),
    );
  }

  Widget _closeShift() {
    final physical =
        int.tryParse(physicalController.text.replaceAll('.', '')) ?? 0;
    final expected = cashExpected;
    return Scaffold(
      body: Center(
        child: _centerCard(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tutup Shift',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 15),
              _summaryRow('Modal awal', money(openingCash)),
              _summaryRow('Total cash', money(cashSales)),
              _summaryRow('Total QRIS', money(qrisSales)),
              _summaryRow('Tambahan cash', money(cashAdded)),
              _summaryRow('Cash seharusnya', money(expected), bold: true),
              const SizedBox(height: 13),
              _field(
                'Uang fisik di laci',
                physicalController,
                hint: 'Rp',
                number: true,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              _summaryRow('Selisih', money(physical - expected), bold: true),
              const SizedBox(height: 8),
              const Text(
                'Antrian berikutnya mulai dari 1',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: () => setState(() => page = PosPage.history),
                    child: const Text('Batal'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        backgroundColor: Colors.white,
                        title: const Text('Konfirmasi tutup shift?'),
                        content: const Text(
                          'Shift akan dikunci dan transaksi berikutnya mulai dari antrian 1.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text('Kembali'),
                          ),
                          FilledButton(
                            onPressed: () {
                              setState(() {
                                closedShifts.add(
                                  ShiftRecord(
                                    cashier: staffName,
                                    openingCash: openingCash,
                                    physicalCash: physical,
                                    cashAdded: cashAdded,
                                    cashAdjustments:
                                        List<CashAdjustment>.unmodifiable(
                                          cashAdjustments,
                                        ),
                                    sales: List<Sale>.unmodifiable(sales),
                                    closedAt: DateTime.now(),
                                  ),
                                );
                                sales.clear();
                                cashAdded = 0;
                                cashAdjustments.clear();
                                queue = 1;
                                openingCash = 0;
                                page = PosPage.login;
                              });
                              Navigator.pop(dialogContext);
                            },
                            child: const Text('Tutup shift'),
                          ),
                        ],
                      ),
                    ),
                    child: const Text('Konfirmasi tutup'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settings() => Scaffold(
    body: Center(
      child: _centerCard(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Setting',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            _summaryRow('Printer', 'Belum terhubung'),
            _summaryRow('Tambahan cash shift ini', money(cashAdded)),
            for (final adjustment in cashAdjustments.reversed.take(3))
              _summaryRow(adjustment.reason, money(adjustment.amount)),
            const SizedBox(height: 12),
            _wideOutline(
              'Tambah cash ke laci',
              Icons.add_card_outlined,
              _addCashDialog,
            ),
            const SizedBox(height: 8),
            _wideOutline(
              'Pilih printer Bluetooth',
              Icons.bluetooth_searching,
              () => _message(
                'Pairing Bluetooth tersedia setelah integrasi printer.',
              ),
            ),
            const SizedBox(height: 8),
            _wideOutline('Tes cetak', Icons.print_outlined, _printReceipt),
            const SizedBox(height: 14),
            _wideOutline(
              'Logout saja (shift tetap open)',
              Icons.logout,
              () => setState(() => page = PosPage.login),
            ),
            const SizedBox(height: 8),
            _wideOutline(
              'Tutup Shift & Logout',
              Icons.lock_outline,
              _requestCloseShift,
            ),
            const SizedBox(height: 8),
            _wideOutline(
              'Back',
              Icons.arrow_back,
              () => setState(() => page = PosPage.dashboard),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _adminPages() {
    final shiftSummaries = <AdminShiftSummary>[
      for (final shift in closedShifts.reversed)
        AdminShiftSummary(
          cashier: shift.cashier,
          openingCash: shift.openingCash,
          cashAdded: shift.cashAdded,
          expectedCash: shift.openingCash + shift.cashAdded + shift.cashSales,
          physicalCash: shift.physicalCash,
          difference: shift.physicalCash -
              shift.openingCash -
              shift.cashAdded -
              shift.cashSales,
        ),
    ];
    if (openingCash > 0 || sales.isNotEmpty || cashAdded > 0) {
      shiftSummaries.add(
        AdminShiftSummary(
          cashier: staffName,
          openingCash: openingCash,
          cashAdded: cashAdded,
          expectedCash: cashExpected,
          physicalCash: 0,
          difference: 0,
        ),
      );
    }

    return AdminPages(
      adminName: staffName,
      revenue: allCashSales + allQrisSales,
      transactionCount: allSales.length,
      cashTotal: allCashSales,
      qrisTotal: allQrisSales,
      shifts: shiftSummaries,
      menus: menus,
      cashiers: cashiers,
      formatCurrency: money,
      onLogout: () => setState(() => page = PosPage.login),
      onSaveMenu: (index, menu) {
        setState(() {
          if (index == null) {
            menus.add(menu);
          } else {
            menus[index] = menu;
          }
        });
      },
      onToggleMenu: (index) => setState(() {
        menus[index].active = !menus[index].active;
      }),
      onRegisterCashier: (name, username, password) {
        setState(() {
          cashiers.add({
            'name': name,
            'username': username,
            'status': 'Aktif',
          });
        });
        _message('Kasir didaftarkan.');
      },
      onToggleCashier: (cashier) => setState(() {
        cashier['status'] =
            cashier['status'] == 'Aktif' ? 'Nonaktif' : 'Aktif';
      }),
      onResetPassword: (username) =>
          _message('Reset password untuk $username siap dihubungkan ke backend.'),
      onViewTransactions: _showAdminTransactions,
      onExport: () => _message('Ekspor laporan siap dihubungkan.'),
    );
  }

  void _showAdminTransactions() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Transaksi harian'),
        content: SizedBox(
          width: 520,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final sale in allSales.toList().reversed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Antrian ${sale.number} · ${sale.customer}'),
                  subtitle: Text(
                    '${sale.method.toUpperCase()}${sale.voided ? ' · VOID' : ''} · '
                    '${sale.items.map((item) => '${item.name} × ${item.quantity}').join(', ')}',
                  ),
                  trailing: Text(money(sale.total)),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? hint,
    bool obscure = false,
    bool number = false,
    ValueChanged<String>? onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 12, color: muted)),
      const SizedBox(height: 5),
      TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        onChanged: onChanged,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );

  Widget _primaryButton(String label, IconData icon, VoidCallback onPressed) =>
      SizedBox(
        width: double.infinity,
        height: 46,
        child: FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(label),
        ),
      );

  Widget _centerCard({required double width, required Widget child}) => Center(
    child: SingleChildScrollView(
      child: Container(
        width: width,
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.all(21),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      ),
    ),
  );

  Widget _summaryRow(String label, String value, {bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: bold ? ink : muted,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _wideOutline(String label, IconData icon, VoidCallback onPressed) =>
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 17),
          label: Text(label),
        ),
      );

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
}

