import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pos_kasir_stevanfleming/admin/admin_pages.dart';
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models/menu_item.dart';
import 'models/pos_models.dart';
import 'printing_engine/print_engine.dart';
import 'printing_engine/print_models.dart';
import 'printing_engine/printer_transport.dart';
import 'services/pos_supabase_service.dart';
import 'utils/number_input_formatter.dart';

const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://kszzrnnmprfexsgjrblh.supabase.co',
);
const supabasePublishableKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
);

bool get isSupabaseConfigured => supabasePublishableKey.isNotEmpty;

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
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  if (isSupabaseConfigured) {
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
    title: 'NotaKu POS Kasir',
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

enum PosPage {
  login,
  openShift,
  dashboard,
  kasirMenus,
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
  final printer = FlutterClassicBluetooth();
  final printerDevices = <BtcDevice>[];
  BtcConnection? printerConnection;
  String? selectedPrinterAddress;
  String? selectedPrinterName;
  StreamSubscription<BtcConnectionState>? printerStatusSubscription;
  bool printerScanning = false;
  bool printerConnecting = false;
  String printMethod = kIsWeb ? 'system' : 'bluetooth';
  PrinterProtocol printerProtocol = PrinterProtocol.escPos;
  int? printerDpi;
  int printerDirectionDegrees = 0;
  Uint8List? lastPrinterCommandBytes;
  PrinterProtocol? lastPrinterProtocol;
  final printerPaperWidthController = TextEditingController(text: '80');
  final printerPaperHeightController = TextEditingController(text: '100');
  final printerContentWidthController = TextEditingController(text: '60');
  final printerContentHeightController = TextEditingController(text: '75');
  final thermalPrintEngine = ThermalPrintEngine();
  bool get printerConnected => printerConnection?.isConnected ?? false;
  late final PosSupabaseService _service = PosSupabaseService(
    configured: isSupabaseConfigured,
  );

  PosPage page = PosPage.login;
  bool checkingSession = false;
  bool isLoggingIn = false;
  bool isOpeningShift = false;
  bool isAdmin = false;

  StaffProfile? currentProfile;
  int? currentShiftId;
  String staffName = '';
  String customer = '';
  int? selectedCustomerId;
  String paymentMethod = 'cash';
  String? pendingRequestId;
  int queue = 1;
  int cashReceived = 0;
  int openingCash = 0;
  int selectedSale = 0;
  String menuSearch = '';
  String kasirMenuSearch = '';
  String saleFilter = '';
  int? togglingMenuId;
  bool refreshingMenus = false;

  DateTime get _nowWib => DateTime.now().toUtc().add(const Duration(hours: 7));
  late DateTime adminSelectedDate = DateTime(
    _nowWib.year,
    _nowWib.month,
    _nowWib.day,
  );
  String? adminSelectedCashierId;
  bool adminReportLoading = false;
  AdminReportData adminReport = const AdminReportData(
    revenue: 0,
    transactionCount: 0,
    cashTotal: 0,
    qrisTotal: 0,
    shifts: [],
    transactions: [],
  );

  final username = TextEditingController();
  final password = TextEditingController();
  final openingController = TextEditingController();
  final physicalController = TextEditingController();
  final shiftDifferenceNoteController = TextEditingController();
  final cashController = TextEditingController();
  final cashAdjustmentController = TextEditingController();
  final cashAdjustmentReasonController = TextEditingController();
  final customerController = TextEditingController();
  final noteController = TextEditingController();

  final menus = <MenuItem>[];
  final order = <OrderLine>[];
  final sales = <Sale>[];
  final cashAdjustments = <CashAdjustment>[];
  final customers = <CustomerItem>[];
  final cashiers = <StaffProfile>[];

  int get total =>
      order.fold(0, (sum, line) => sum + line.menu.price * line.qty);
  int get itemCount => order.fold(0, (sum, line) => sum + line.qty);
  int get cashAdded =>
      cashAdjustments.fold(0, (sum, item) => sum + item.amount);
  int get cashSales => sales
      .where((sale) => !sale.voided && sale.method == 'cash')
      .fold(0, (sum, sale) => sum + sale.total);
  int get qrisSales => sales
      .where((sale) => !sale.voided && sale.method == 'qris')
      .fold(0, (sum, sale) => sum + sale.total);
  int get cashExpected => openingCash + cashSales + cashAdded;

  String money(int value) =>
      'Rp ${value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';
  String get today {
    final wib = _nowWib;
    return '${wib.day.toString().padLeft(2, '0')}/${wib.month.toString().padLeft(2, '0')}/${wib.year}';
  }

  String _saleTime(Sale sale) {
    final value = sale.createdAt;
    if (value == null) return today;
    return '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year} '
        '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _refreshMenus() async {
    if (refreshingMenus) return;
    setState(() => refreshingMenus = true);
    try {
      final updated = await _service.fetchMenus();
      if (!mounted) return;
      setState(() {
        menus
          ..clear()
          ..addAll(updated);
        for (final line in order) {
          final fresh = updated.where((menu) => menu.id == line.menu.id);
          if (fresh.isNotEmpty) line.menu = fresh.first;
        }
      });
      _message('Menu berhasil diperbarui.');
    } on PosServiceException catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => refreshingMenus = false);
    }
  }

  @override
  void initState() {
    super.initState();
    if (isSupabaseConfigured) {
      checkingSession = true;
      _restoreSession();
    }
  }

  @override
  void dispose() {
    printerStatusSubscription?.cancel();
    printerConnection?.dispose();
    printerPaperWidthController.dispose();
    printerPaperHeightController.dispose();
    printerContentWidthController.dispose();
    printerContentHeightController.dispose();
    username.dispose();
    password.dispose();
    openingController.dispose();
    physicalController.dispose();
    shiftDifferenceNoteController.dispose();
    cashController.dispose();
    cashAdjustmentController.dispose();
    cashAdjustmentReasonController.dispose();
    customerController.dispose();
    noteController.dispose();
    super.dispose();
  }

  Future<void> _scanPrinters() async {
    try {
      final permission = await printer.requestPermissions();
      if (permission != BtcPermissionStatus.granted &&
          permission != BtcPermissionStatus.notRequired) {
        _message('Izin Bluetooth belum diberikan.');
        return;
      }
      setState(() {
        printerScanning = true;
        printerDevices.clear();
      });
      final paired = await printer.getPairedDevices();
      final nearby = await printer.scan(timeout: const Duration(seconds: 10));
      final devicesByAddress = <String, BtcDevice>{
        for (final device in paired) device.address: device,
        for (final device in nearby) device.address: device,
      };
      if (mounted) {
        setState(() {
          printerDevices
            ..clear()
            ..addAll(devicesByAddress.values);
        });
      }
    } catch (e) {
      if (mounted) _message('Gagal mencari printer: $e');
    } finally {
      if (mounted) setState(() => printerScanning = false);
    }
  }

  Future<void> _choosePrinter(BtcDevice device) async {
    setState(() => printerConnecting = true);
    try {
      if (device.bondState != BtcBondState.bonded) {
        final paired = await printer.bondDevice(device.address);
        if (!paired) {
          throw Exception('Pairing dibatalkan atau gagal.');
        }
      }
      // A powered-off printer invalidates the native connection ID. Cleanup of
      // that stale ID can itself throw, so always continue to a fresh connect.
      await _discardPrinterConnection();
      selectedPrinterAddress = device.address;
      selectedPrinterName = device.displayName;
      printerConnection = await printer.connect(address: device.address);
      _listenToPrinterConnection();
      if (mounted) {
        Navigator.of(context).pop();
        setState(() {});
        _message('Terhubung ke printer ${device.displayName}.');
      }
    } catch (e) {
      if (mounted) _message('Gagal menghubungkan printer: $e');
    } finally {
      if (mounted) setState(() => printerConnecting = false);
    }
  }

  Future<void> _discardPrinterConnection() async {
    await printerStatusSubscription?.cancel();
    printerStatusSubscription = null;
    final stale = printerConnection;
    printerConnection = null;
    if (stale == null) return;
    try {
      await stale.close();
    } catch (_) {
      // The plugin may already have forgotten this connection after power loss.
    } finally {
      stale.dispose();
    }
  }

  void _listenToPrinterConnection() {
    final connection = printerConnection;
    if (connection == null) return;
    printerStatusSubscription = connection.stateStream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  Future<BtcConnection?> _reconnectSelectedPrinter() async {
    final address = selectedPrinterAddress;
    if (address == null || address.isEmpty) return null;
    await _discardPrinterConnection();
    final connection = await printer.connect(address: address);
    printerConnection = connection;
    _listenToPrinterConnection();
    if (mounted) setState(() {});
    return connection;
  }

  Future<void> _showPrinterPicker() async {
    var firstScanStarted = false;
    setState(() => printerScanning = true);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          if (!firstScanStarted) {
            firstScanStarted = true;
            unawaited(() async {
              await _scanPrinters();
              if (dialogContext.mounted) update(() {});
            }());
          }
          return AlertDialog(
            backgroundColor: Colors.white,
            title: const Text('Pilih printer Bluetooth'),
            content: SizedBox(
              width: 440,
              height: 320,
              child: Builder(
                builder: (context) {
                  final devices = printerDevices;
                  return devices.isEmpty
                      ? Center(
                          child: Text(
                            printerScanning
                                ? 'Mencari printer... Pastikan printer menyala dan sudah dipair.'
                                : 'Printer tidak ditemukan. Coba pindai lagi.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.separated(
                          itemCount: devices.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final device = devices[index];
                            return ListTile(
                              leading: const Icon(Icons.print_outlined),
                              title: Text(device.displayName),
                              subtitle: Text(device.address),
                              trailing: device.bondState == BtcBondState.bonded
                                  ? const Icon(Icons.bluetooth_connected)
                                  : null,
                              onTap: printerConnecting
                                  ? null
                                  : () => _choosePrinter(device),
                            );
                          },
                        );
                },
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: printerScanning
                    ? null
                    : () async {
                        update(() => printerScanning = true);
                        await _scanPrinters();
                        if (dialogContext.mounted) update(() {});
                      },
                icon: const Icon(Icons.refresh),
                label: const Text('Pindai lagi'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Tutup'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _restoreSession() async {
    try {
      final profile = await _service.restoreSession();
      if (!mounted) return;
      if (profile != null) {
        await _enterForProfile(profile);
      }
    } on PosServiceException catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => checkingSession = false);
    }
  }

  Future<void> _loginSubmit() async {
    if (isLoggingIn) return;
    setState(() => isLoggingIn = true);
    try {
      final profile = await _service.signIn(
        username: username.text,
        password: password.text,
      );
      if (!mounted) return;
      password.clear();
      await _enterForProfile(profile);
    } on PosServiceException catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => isLoggingIn = false);
    }
  }

  Future<void> _enterForProfile(StaffProfile profile) async {
    currentProfile = profile;
    isAdmin = profile.role == 'admin';
    staffName = profile.name;

    if (isAdmin) {
      await _loadAdminInitialData();
      if (!mounted) return;
      setState(() => page = PosPage.admin);
      return;
    }

    final results = await Future.wait([
      _service.fetchMenus(),
      _service.fetchCustomers(),
      _service.fetchOpenShift(profile.id),
    ]);

    if (!mounted) return;
    final loadedMenus = results[0] as List<MenuItem>;
    final loadedCustomers = results[1] as List<CustomerItem>;
    final openShift = results[2] as OpenShiftState?;

    setState(() {
      menus
        ..clear()
        ..addAll(loadedMenus);
      customers
        ..clear()
        ..addAll(loadedCustomers);
      order.clear();
      pendingRequestId = null;
      customer = '';
      selectedCustomerId = null;

      if (openShift != null) {
        _applyOpenShift(openShift);
        page = PosPage.dashboard;
      } else {
        _clearShiftState();
        openingController.clear();
        page = PosPage.openShift;
      }
    });
  }

  void _applyOpenShift(OpenShiftState openShift) {
    currentShiftId = openShift.shift.id;
    openingCash = openShift.shift.openingCash;
    queue = openShift.shift.lastQueue + 1;
    sales
      ..clear()
      ..addAll(openShift.sales);
    cashAdjustments
      ..clear()
      ..addAll(openShift.adjustments);
  }

  void _clearShiftState() {
    currentShiftId = null;
    openingCash = 0;
    queue = 1;
    sales.clear();
    cashAdjustments.clear();
    order.clear();
    pendingRequestId = null;
    customer = '';
    selectedCustomerId = null;
  }

  Future<void> _logout() async {
    await _service.signOut();
    if (!mounted) return;
    setState(() {
      currentProfile = null;
      isAdmin = false;
      staffName = '';
      password.clear();
      _clearShiftState();
      page = PosPage.login;
    });
  }

  Future<void> _loadAdminInitialData() async {
    setState(() => adminReportLoading = true);
    try {
      final results = await Future.wait([
        _service.fetchMenus(),
        _service.fetchCashiers(),
        _service.fetchAdminReport(
          date: adminSelectedDate,
          cashierId: adminSelectedCashierId,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        menus
          ..clear()
          ..addAll(results[0] as List<MenuItem>);
        cashiers
          ..clear()
          ..addAll(results[1] as List<StaffProfile>);
        adminReport = results[2] as AdminReportData;
      });
    } on PosServiceException catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => adminReportLoading = false);
    }
  }

  Future<void> _loadAdminReport(DateTime date, String? cashierId) async {
    setState(() {
      adminSelectedDate = date;
      adminSelectedCashierId = cashierId;
      adminReportLoading = true;
    });
    try {
      final report = await _service.fetchAdminReport(
        date: date,
        cashierId: cashierId,
      );
      if (!mounted) return;
      setState(() => adminReport = report);
    } on PosServiceException catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => adminReportLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (checkingSession) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    switch (page) {
      case PosPage.login:
        return _login();
      case PosPage.openShift:
        return _openShift();
      case PosPage.dashboard:
        return _workspace(body: _dashboard(), active: 0);
      case PosPage.kasirMenus:
        return _workspace(body: _kasirMenuStatus(), active: 1);
      case PosPage.history:
        return _workspace(body: _history(), active: 2);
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
      child: SingleChildScrollView(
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
                Image.asset(
                  'assets/branding/notaku_logo_cropped.png',
                  width: 120,
                  height: 120,
                  fit: BoxFit.contain,
                  semanticLabel: 'NotaKu POS Kasir',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Masuk ke NotaKu',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 22),
                _field('Username', username, hint: 'username'),
                const SizedBox(height: 13),
                _field(
                  'Password',
                  password,
                  hint: '••••••••',
                  obscure: true,
                  onSubmitted: (_) => _loginSubmit(),
                ),
                const SizedBox(height: 20),
                _primaryButton(
                  isLoggingIn ? 'Memproses...' : 'Login',
                  Icons.login_rounded,
                  isLoggingIn ? null : _loginSubmit,
                ),
              ],
            ),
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
          Text(
            'Kasir: $staffName. Masukkan modal awal uang tunai di laci.',
            style: const TextStyle(color: muted),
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
                onPressed: isOpeningShift ? null : _logout,
                child: const Text('Logout'),
              ),
              const Spacer(),
              FilledButton(
                onPressed: isOpeningShift ? null : _submitOpenShift,
                child: Text(isOpeningShift ? 'Membuka...' : 'Buka shift'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Future<void> _submitOpenShift() async {
    final raw = openingController.text.replaceAll('.', '').trim();
    final modalAwal = raw.isEmpty ? 0 : int.tryParse(raw);
    if (modalAwal == null || modalAwal < 0) {
      _message('Masukkan nominal modal awal yang valid.');
      return;
    }

    setState(() => isOpeningShift = true);
    try {
      final openShift = await _service.openShift(modalAwal);
      if (!mounted) return;
      setState(() {
        _applyOpenShift(openShift);
        page = PosPage.dashboard;
      });
    } on PosServiceException catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => isOpeningShift = false);
    }
  }

  Widget _workspace({required Widget body, required int active}) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 700;
          return Column(
            children: [
              _cashierHeader(compact: compact),
              Expanded(
                child: compact
                    ? body
                    : Row(
                        children: [
                          _navRail(active: active),
                          Expanded(child: body),
                        ],
                      ),
              ),
              if (compact)
                NavigationBar(
                  height: 66,
                  selectedIndex: active,
                  onDestinationSelected: (index) {
                    switch (index) {
                      case 0:
                        setState(() => page = PosPage.dashboard);
                      case 1:
                        setState(() => page = PosPage.kasirMenus);
                      case 2:
                        setState(() => page = PosPage.history);
                      case 3:
                        _requestCloseShift();
                    }
                  },
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.point_of_sale_outlined),
                      label: 'Transaksi',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.restaurant_menu_outlined),
                      label: 'Menu',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.receipt_long_outlined),
                      label: 'Riwayat',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.lock_outline),
                      label: 'Tutup shift',
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    ),
  );

  Widget _cashierHeader({bool compact = false}) => Container(
    height: compact ? 54 : 62,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: compact
        ? Row(
            children: [
              Image.asset(
                'assets/branding/notaku_mark.png',
                width: 30,
                height: 30,
                fit: BoxFit.contain,
                semanticLabel: 'Logo NotaKu',
              ),
              const SizedBox(width: 7),
              const Text(
                'NotaKu',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const Spacer(),
              Text('#$queue', style: const TextStyle(color: muted)),
              IconButton(
                tooltip: customer.isEmpty ? 'Pilih customer' : customer,
                onPressed: _chooseCustomer,
                icon: const Icon(Icons.person_outline),
              ),
              IconButton(
                tooltip: 'Setting',
                onPressed: () => setState(() => page = PosPage.settings),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          )
        : Row(
            children: [
              Image.asset(
                'assets/branding/notaku_mark.png',
                width: 36,
                height: 36,
                fit: BoxFit.contain,
                semanticLabel: 'Logo NotaKu',
              ),
              const SizedBox(width: 8),
              const Text(
                'NotaKu POS Kasir',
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
          'Menu',
          Icons.restaurant_menu_outlined,
          1,
          active,
          () => setState(() => page = PosPage.kasirMenus),
        ),
        _navButton(
          'Hasil transaksi',
          Icons.receipt_long_outlined,
          2,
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
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Pilih menu',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Perbarui menu dan harga',
                onPressed: refreshingMenus ? null : _refreshMenus,
                icon: refreshingMenus
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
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
            child: activeMenus.isEmpty
                ? const Center(
                    child: Text(
                      'Tidak ada menu aktif.',
                      style: TextStyle(color: muted),
                    ),
                  )
                : GridView.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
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
                        child: Row(
                          children: [
                            if (menu.imageUrl.isNotEmpty) ...[
                              _menuImage(menu.imageUrl, size: 42),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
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
                                    style: const TextStyle(
                                      color: blueDark,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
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

  Widget _menuImage(String url, {required double size}) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: Container(
      width: size,
      height: size,
      color: const Color(0xFFF3F6FA),
      child: url.isEmpty
          ? Icon(Icons.fastfood_outlined, size: size * 0.48, color: muted)
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Icon(
                Icons.broken_image_outlined,
                size: size * 0.48,
                color: muted,
              ),
            ),
    ),
  );

  Widget _kasirMenuStatus() {
    final visible = menus
        .where(
          (menu) =>
              menu.name.toLowerCase().contains(kasirMenuSearch.toLowerCase()),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Status ketersediaan menu',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Nonaktifkan menu bila stok habis agar tidak bisa dipesan di halaman Transaksi.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 46,
            child: TextField(
              onChanged: (value) => setState(() => kasirMenuSearch = value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Cari menu',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: visible.isEmpty
                ? const Center(
                    child: Text(
                      'Tidak ada menu.',
                      style: TextStyle(color: muted),
                    ),
                  )
                : ListView.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final menu = visible[index];
                      final isBusy = togglingMenuId == menu.id;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: _menuImage(menu.imageUrl, size: 42),
                        title: Text(
                          menu.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: menu.active ? ink : muted,
                          ),
                        ),
                        subtitle: Text(
                          '${money(menu.price)}  ·  ${menu.active ? 'Tersedia' : 'Habis / Nonaktif'}',
                          style: TextStyle(
                            color: menu.active ? Colors.green.shade700 : muted,
                            fontSize: 12,
                          ),
                        ),
                        trailing: Switch(
                          value: menu.active,
                          onChanged: (menu.id == null || isBusy)
                              ? null
                              : (_) => _toggleKasirMenu(menu),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleKasirMenu(MenuItem menu) async {
    if (menu.id == null) return;
    setState(() => togglingMenuId = menu.id);
    try {
      final updated = await _service.toggleMenuActive(menu);
      if (!mounted) return;
      setState(() {
        final idx = menus.indexWhere((m) => m.id == updated.id);
        if (idx >= 0) {
          menus[idx] = updated;
        }
      });
      _message(
        updated.active
            ? '${updated.name} diaktifkan.'
            : '${updated.name} dinonaktifkan (stok habis).',
      );
    } on PosServiceException catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => togglingMenuId = null);
    }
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
          scrollable: true,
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
                  final trimmedNote = noteController.text.trim();
                  final existing = order
                      .where(
                        (line) =>
                            (line.menu.id != null
                                ? line.menu.id == menu.id
                                : line.menu == menu) &&
                            line.note == trimmedNote &&
                            line.type == type,
                      )
                      .firstOrNull;
                  if (existing == null) {
                    order.add(
                      OrderLine(menu, qty, note: trimmedNote, type: type),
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
          scrollable: true,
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
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final matches = customers
              .where(
                (item) => item.name.toLowerCase().contains(
                  customerController.text.toLowerCase(),
                ),
              )
              .toList();
          return AlertDialog(
            backgroundColor: Colors.white,
            scrollable: true,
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
                        for (final item in matches)
                          ListTile(
                            title: Text(item.name),
                            onTap: saving
                                ? null
                                : () {
                                    setState(() {
                                      customer = item.name;
                                      selectedCustomerId = item.id;
                                    });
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
                        onPressed: saving
                            ? null
                            : () async {
                                final formattedName = _titleCase(
                                  customerController.text.trim(),
                                );
                                update(() => saving = true);
                                try {
                                  final saved = await _service
                                      .createOrGetCustomer(formattedName);
                                  if (!mounted) return;
                                  setState(() {
                                    if (!customers.any(
                                      (c) => c.id == saved.id,
                                    )) {
                                      customers.add(saved);
                                      customers.sort(
                                        (a, b) => a.name
                                            .toLowerCase()
                                            .compareTo(b.name.toLowerCase()),
                                      );
                                    }
                                    customer = saved.name;
                                    selectedCustomerId = saved.id;
                                  });
                                  if (dialogContext.mounted) {
                                    Navigator.pop(dialogContext);
                                  }
                                } on PosServiceException catch (e) {
                                  if (mounted) _message(e.message);
                                  if (dialogContext.mounted) {
                                    update(() => saving = false);
                                  }
                                }
                              },
                        icon: const Icon(Icons.add),
                        label: Text(
                          saving
                              ? 'Menyimpan...'
                              : 'Tambah “${customerController.text.trim()}”',
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Tutup'),
              ),
              FilledButton.tonal(
                onPressed: saving
                    ? null
                    : () {
                        setState(() {
                          customer = '';
                          selectedCustomerId = null;
                        });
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
    if (currentShiftId == null) {
      _message('Shift belum dibuka.');
      return;
    }

    paymentMethod = 'cash';
    cashController.clear();
    cashReceived = 0;
    var isPaying = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final rawCash = cashController.text.replaceAll('.', '').trim();
          final parsedCash = rawCash.isEmpty
              ? 0
              : (int.tryParse(rawCash) ?? -1);
          final change = parsedCash - total;
          final invalidCash = paymentMethod == 'cash' && change < 0;

          Future<void> confirmPay() async {
            if (isPaying || invalidCash) return;
            update(() => isPaying = true);
            try {
              final requestId = pendingRequestId ??= _newRequestId();
              int? customerId = selectedCustomerId;
              var customerName = customer.trim();
              if (customerId == null && customerName.isNotEmpty) {
                final created = await _service.createOrGetCustomer(
                  customerName,
                );
                customerId = created.id;
                customerName = created.name;
              }

              final paidAmount = paymentMethod == 'cash' ? parsedCash : total;
              final savedSale = await _service.submitTransaction(
                requestId: requestId,
                shiftId: currentShiftId!,
                customerId: customerId,
                customerName: customerName,
                method: paymentMethod,
                cashReceived: paidAmount,
                items: List<OrderLine>.unmodifiable(order),
              );

              if (!mounted) return;
              setState(() {
                final existingIndex = sales.indexWhere(
                  (s) =>
                      (savedSale.id != null && s.id == savedSale.id) ||
                      s.requestId == savedSale.requestId,
                );
                if (existingIndex >= 0) {
                  sales[existingIndex] = savedSale;
                } else {
                  sales.add(savedSale);
                }
                cashReceived = savedSale.cashReceived;
                queue = math.max(queue, savedSale.number) + 1;
                order.clear();
                pendingRequestId = null;
                page = PosPage.success;
              });
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            } on PosServiceException catch (e) {
              if (mounted) _message(e.message);
              if (dialogContext.mounted) update(() => isPaying = false);
            }
          }

          return PopScope(
            canPop: !isPaying,
            child: AlertDialog(
              backgroundColor: Colors.white,
              scrollable: true,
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
                      onSelectionChanged: isPaying
                          ? null
                          : (value) =>
                                update(() => paymentMethod = value.first),
                    ),
                    if (paymentMethod == 'cash') ...[
                      const SizedBox(height: 12),
                      _field(
                        'Jumlah cash',
                        cashController,
                        hint: 'Rp',
                        number: true,
                        enabled: !isPaying,
                        onChanged: (_) => update(() {}),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 7,
                        children: [
                          for (final option in <(String, int)>[
                            ('Uang pas', total),
                            ('50 rb', 50000),
                            ('100 rb', 100000),
                          ])
                            OutlinedButton(
                              onPressed: isPaying
                                  ? null
                                  : () {
                                      cashController.text = money(option.$2)
                                          .replaceFirst('Rp ', '');
                                      update(() {});
                                    },
                              child: Text(option.$1),
                            ),
                        ],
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
                  onPressed: isPaying
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: (isPaying || invalidCash) ? null : confirmPay,
                  child: Text(isPaying ? 'Memproses...' : 'Bayar'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _success() {
    final lastSale = sales.isEmpty ? null : sales.last;
    return Scaffold(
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
              _summaryRow(
                'No. antrian',
                'No ${lastSale?.number ?? (queue - 1)}',
              ),
              _summaryRow('Total', money(lastSale?.total ?? 0), bold: true),
              _summaryRow(
                'Kembalian',
                money(
                  lastSale != null && lastSale.method == 'cash'
                      ? lastSale.changeAmount
                      : 0,
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _printKitchen,
                    icon: const Icon(Icons.restaurant_outlined),
                    label: const Text('Cetak Dapur'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _previewReceipt,
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Cetak Nota'),
                  ),
                  FilledButton(
                    onPressed: () => setState(() {
                      customer = '';
                      selectedCustomerId = null;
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
  }

  Sale? get _saleForPrint {
    if (page == PosPage.detail && sales.isNotEmpty) {
      return sales[selectedSale.clamp(0, sales.length - 1)];
    }
    return sales.isEmpty ? null : sales.last;
  }

  Future<void> _sendPrinterTicket(
    List<String> lines, {
    Set<int> boldLines = const {},
    Set<int> centeredLines = const {},
  }) async {
    try {
      var connection = printerConnection;
      if (connection == null || !connection.isConnected) {
        connection = await _reconnectSelectedPrinter();
      }
      if (connection == null || !connection.isConnected) {
        _message('Printer terputus. Pilih ulang printer dari Setting.');
        return;
      }
      final document = PrintDocument(
        title: 'NotaKu',
        elements: [
          for (var index = 0; index < lines.length; index++)
            PrintText(
              lines[index],
              alignment: centeredLines.contains(index)
                  ? PrintAlignment.center
                  : PrintAlignment.left,
              bold: boldLines.contains(index),
            ),
        ],
      );
      final result = await thermalPrintEngine.print(
        document: document,
        config: PrinterConfig(
          protocol: printerProtocol,
          paperWidthMm: double.tryParse(printerPaperWidthController.text) ?? 80,
          paperHeightMm:
              double.tryParse(printerPaperHeightController.text) ?? 100,
          contentWidthMm:
              double.tryParse(printerContentWidthController.text) ?? 60,
          contentHeightMm:
              double.tryParse(printerContentHeightController.text) ?? 75,
          directionDegrees: printerDirectionDegrees,
          dotsPerInch: printerDpi,
        ),
        transport: BluetoothClassicPrinterTransport(connection),
      );
      if (mounted) {
        setState(() {
          lastPrinterCommandBytes = result.commandBytes;
          lastPrinterProtocol = printerProtocol;
        });
        _message(
          'Data ${result.byteLength} byte dikirim. '
          'Status hasil cetak belum terverifikasi oleh printer.',
        );
      }
    } on PrintEngineException catch (error) {
      if (mounted) {
        final cause = error.cause == null ? '' : ' (${error.cause})';
        _message('${error.stage.name}: ${error.message}$cause');
      }
    } catch (error) {
      if (mounted) _message('Gagal mencetak: $error');
    }
  }

  Future<void> _printSystemTicket(String title, List<String> lines) async {
    try {
      final document = pw.Document();
      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat(
            80 * PdfPageFormat.mm,
            200 * PdfPageFormat.mm,
            marginAll: 4 * PdfPageFormat.mm,
          ),
          build: (context) => [
            for (var index = 0; index < lines.length; index++)
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(
                  lines[index],
                  textAlign: index == 0
                      ? pw.TextAlign.center
                      : pw.TextAlign.left,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: index == 0
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                  ),
                ),
              ),
          ],
        ),
      );
      final printed = await Printing.layoutPdf(
        name: 'NotaKu-$title',
        onLayout: (_) => document.save(),
      );
      if (printed && mounted) _message('Dokumen dikirim ke dialog printer.');
    } catch (e) {
      if (mounted) _message('Gagal membuka cetak sistem: $e');
    }
  }

  Future<void> _outputTicket(
    String title,
    List<String> lines, {
    Set<int> boldLines = const {},
    Set<int> centeredLines = const {},
  }) async {
    if (printMethod == 'system') {
      await _printSystemTicket(title, lines);
      return;
    }
    if (printMethod == 'bluetooth' && !printerConnected) {
      _message('Printer Bluetooth belum tersambung. Pilih printer di Setting.');
      return;
    }
    await _sendPrinterTicket(
      lines,
      boldLines: boldLines,
      centeredLines: centeredLines,
    );
  }

  Future<void> _showTicketPreview(
    String title,
    List<String> lines, {
    Set<int> boldLines = const {},
    Set<int> centeredLines = const {},
  }) async {
    final connected = printerConnected;
    final canPrint = printMethod == 'system' || connected;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          height: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!canPrint || printMethod == 'system') ...[
                Text(
                  printMethod == 'system'
                      ? 'Cetak akan memakai dialog printer sistem. Pilih printer, atau simpan sebagai PDF.'
                      : 'Printer belum tersambung. Ini hanya preview; dokumen belum tercetak.',
                  style: const TextStyle(
                    color: Color(0xFF9A5B00),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Flexible(
                child: SingleChildScrollView(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    color: const Color(0xFFF5F6F8),
                    child: SelectableText(
                      lines.join('\n'),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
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
          if (canPrint)
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await _outputTicket(
                  title,
                  lines,
                  boldLines: boldLines,
                  centeredLines: centeredLines,
                );
              },
              icon: const Icon(Icons.print_outlined),
              label: Text(
                printMethod == 'system' ? 'Cetak / Simpan PDF' : 'Cetak',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _printKitchen() async {
    final sale = _saleForPrint;
    if (sale == null) {
      _message('Belum ada transaksi untuk dicetak.');
      return;
    }
    final lines = <String>[
      'TIKET DAPUR',
      'ANTRIAN ${sale.number}',
      'Customer: ${sale.customer}',
      'Waktu: ${_saleTime(sale)}',
      '--------------------------------',
      for (final item in sale.items) ...[
        '${item.quantity}x ${item.name}',
        '   ${_orderTypeLabel(item.type)}',
        if (item.note.isNotEmpty) '   Note: ${item.note}',
      ],
    ];
    if (printMethod == 'bluetooth' && !printerConnected) {
      await _showTicketPreview(
        'Preview Tiket Dapur',
        lines,
        boldLines: {0, 1},
        centeredLines: {0},
      );
      return;
    }
    await _outputTicket(
      'Tiket-Dapur-${sale.number}',
      lines,
      boldLines: {0, 1},
      centeredLines: {0},
    );
  }

  Future<void> _previewReceipt() async {
    final sale = _saleForPrint;
    if (sale == null) {
      _message('Belum ada transaksi untuk ditampilkan.');
      return;
    }
    final lines = <String>[
      'NOTAKU POS KASIR',
      'No antrian: ${sale.number}  ID: POS-${sale.id ?? sale.number}',
      'Kasir: $staffName',
      'Customer: ${sale.customer}',
      'Waktu: ${_saleTime(sale)}',
      '--------------------------------',
      for (final item in sale.items) ...[
        '${item.name} x ${item.quantity}',
        '  ${money(item.unitPrice * item.quantity)}',
      ],
      '--------------------------------',
      'TOTAL: ${money(sale.total)}',
      'Metode: ${_paymentLabel(sale.method)}',
      if (sale.method == 'cash') 'Diterima: ${money(sale.cashReceived)}',
      if (sale.method == 'cash')
        'Kembalian: ${money(sale.cashReceived - sale.total)}',
      'Terima kasih',
    ];
    final totalLineIndex = lines.indexWhere(
      (line) => line.startsWith('TOTAL:'),
    );
    await _showTicketPreview(
      'Preview Nota',
      lines,
      boldLines: {0, totalLineIndex},
      centeredLines: {0},
    );
  }

  Future<void> _printReceipt() async {
    final sale = _saleForPrint;
    if (sale == null) {
      _message('Belum ada transaksi untuk dicetak.');
      return;
    }
    final lines = <String>[
      'NOTAKU POS KASIR',
      'No antrian: ${sale.number}  ID: POS-${sale.id ?? sale.number}',
      'Kasir: $staffName',
      'Customer: ${sale.customer}',
      'Waktu: ${_saleTime(sale)}',
      '--------------------------------',
      for (final item in sale.items) ...[
        '${item.name} x ${item.quantity}',
        '  ${money(item.unitPrice * item.quantity)}',
      ],
      '--------------------------------',
      'TOTAL: ${money(sale.total)}',
      'Metode: ${_paymentLabel(sale.method)}',
      if (sale.method == 'cash') 'Diterima: ${money(sale.cashReceived)}',
      if (sale.method == 'cash')
        'Kembalian: ${money(sale.cashReceived - sale.total)}',
      'Terima kasih',
    ];
    final totalLineIndex = lines.indexWhere(
      (line) => line.startsWith('TOTAL:'),
    );
    await _outputTicket(
      'Nota-${sale.number}',
      lines,
      boldLines: {0, totalLineIndex},
      centeredLines: {0},
    );
  }

  Future<void> _printTest() async {
    await _outputTicket(
      'Tes-Cetak',
      ['TES CETAK', 'NotaKu POS Kasir', today],
      boldLines: {0},
      centeredLines: {0},
    );
  }

  Future<void> _showPrintDebug() async {
    final bytes = lastPrinterCommandBytes;
    if (bytes == null) {
      _message('Belum ada perintah cetak yang dibuat.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Perintah cetak terakhir'),
        content: SizedBox(
          width: 520,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Protocol: ${lastPrinterProtocol?.name ?? printerProtocol.name} '
                '· ${bytes.length} byte',
              ),
              const SizedBox(height: 8),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    rawBytesHex(bytes),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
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
        ],
      ),
    );
  }

  Widget _history() => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 760;
      final visibleSales = sales.reversed
          .where(
            (sale) =>
                saleFilter.isEmpty ||
                sale.customer.toLowerCase().contains(
                  saleFilter.toLowerCase(),
                ) ||
                sale.number.toString().contains(saleFilter),
          )
          .toList(growable: false);
      final summary = Column(
        children: [
          _summaryRow('Cash', money(cashSales)),
          _summaryRow('QRIS', money(qrisSales)),
          _summaryRow(
            'Total pendapatan',
            money(cashSales + qrisSales),
            bold: true,
          ),
          _summaryRow('Cash di kasir awal', money(openingCash)),
          _summaryRow('Mutasi kas (net)', money(cashAdded)),
          _summaryRow('Cash seharusnya', money(cashExpected)),
        ],
      );
      final search = TextField(
        onChanged: (value) => setState(() => saleFilter = value),
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          hintText: 'Cari customer / antrian',
        ),
      );

      return SingleChildScrollView(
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
            if (compact) ...[
              summary,
              const SizedBox(height: 8),
              search,
            ] else
              Row(
                children: [
                  Expanded(child: summary),
                  const SizedBox(width: 18),
                  SizedBox(width: 220, child: search),
                ],
              ),
            const Divider(height: 22),
            if (sales.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Belum ada transaksi pada shift ini.',
                  style: TextStyle(color: muted),
                ),
              )
            else if (visibleSales.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Tidak ada transaksi yang cocok dengan pencarian.',
                  style: TextStyle(color: muted),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visibleSales.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final sale = visibleSales[index];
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
                    subtitle: Text(
                      '${_paymentLabel(sale.method)}  ·  ${_saleTime(sale)}',
                    ),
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
            const SizedBox(height: 12),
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
    },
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
              if (sale.voided && (sale.voidReason ?? '').isNotEmpty)
                _summaryRow('Alasan void', sale.voidReason!),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  OutlinedButton(
                    onPressed: () => setState(() => page = PosPage.history),
                    child: const Text('Back'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _previewReceipt,
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Cetak Nota'),
                  ),
                  FilledButton.icon(
                    onPressed: _printKitchen,
                    icon: const Icon(Icons.restaurant_outlined),
                    label: const Text('Cetak Dapur'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _voidSale(Sale sale, {bool returnToAdmin = false}) async {
    if (sale.id == null) return;
    final reason = TextEditingController();
    var submitting = false;
    String? errorText;

    final voided = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !submitting,
          child: AlertDialog(
            backgroundColor: Colors.white,
            title: const Text('Void transaksi'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _field(
                    'Alasan void',
                    reason,
                    hint: 'Wajib diisi',
                    enabled: !submitting,
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting
                    ? null
                    : () => Navigator.pop(dialogContext, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: submitting
                    ? null
                    : () async {
                        final text = reason.text.trim();
                        if (text.isEmpty) {
                          update(() => errorText = 'Alasan void wajib diisi.');
                          return;
                        }
                        update(() {
                          submitting = true;
                          errorText = null;
                        });
                        try {
                          await _service.voidTransaction(
                            transactionId: sale.id!,
                            reason: text,
                          );
                          sale.voidReason = text;
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } on PosServiceException catch (e) {
                          if (dialogContext.mounted) {
                            update(() {
                              submitting = false;
                              errorText = e.message;
                            });
                          }
                        }
                      },
                child: Text(submitting ? 'Memproses...' : 'Konfirmasi void'),
              ),
            ],
          ),
        ),
      ),
    );

    reason.dispose();
    if (voided == true && mounted) {
      setState(() {
        sale.voided = true;
        if (!returnToAdmin) page = PosPage.history;
      });
      if (returnToAdmin) {
        await _loadAdminReport(adminSelectedDate, adminSelectedCashierId);
      }
      _message('Transaksi berhasil di-void.');
    }
  }

  void _requestCloseShift() {
    physicalController.clear();
    shiftDifferenceNoteController.clear();
    setState(() => page = PosPage.closeShift);
  }

  Future<void> _addCashDialog() async {
    if (currentShiftId == null) {
      _message('Shift belum dibuka.');
      return;
    }

    cashAdjustmentController.clear();
    cashAdjustmentReasonController.clear();
    var submitting = false;
    var isWithdrawal = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !submitting,
          child: AlertDialog(
            backgroundColor: Colors.white,
            scrollable: true,
            title: Text(
              isWithdrawal ? 'Catat cash keluar' : 'Tambah cash ke laci',
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Tambah')),
                      ButtonSegment(value: true, label: Text('Pengeluaran')),
                    ],
                    selected: {isWithdrawal},
                    onSelectionChanged: submitting
                        ? null
                        : (value) => update(() => isWithdrawal = value.first),
                  ),
                  const SizedBox(height: 12),
                  _field(
                    'Jumlah cash',
                    cashAdjustmentController,
                    hint: 'Rp',
                    number: true,
                    enabled: !submitting,
                  ),
                  const SizedBox(height: 12),
                  _field(
                    'Alasan',
                    cashAdjustmentReasonController,
                    hint: isWithdrawal
                        ? 'Contoh: beli kebutuhan toko'
                        : 'Contoh: tambah uang kecil',
                    enabled: !submitting,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting
                    ? null
                    : () => Navigator.pop(dialogContext),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: submitting
                    ? null
                    : () async {
                        final amount = int.tryParse(
                          cashAdjustmentController.text.replaceAll('.', ''),
                        );
                        final reason = cashAdjustmentReasonController.text
                            .trim();
                        if (amount == null ||
                            amount <= 0 ||
                            reason.isEmpty ||
                            (isWithdrawal && amount > cashExpected)) {
                          _message(
                            isWithdrawal &&
                                    amount != null &&
                                    amount > cashExpected
                                ? 'Pengeluaran melebihi cash yang tersedia.'
                                : 'Masukkan nominal positif dan alasan.',
                          );
                          return;
                        }
                        update(() => submitting = true);
                        try {
                          final adjustment = isWithdrawal
                              ? await _service.withdrawCashFromShift(
                                  shiftId: currentShiftId!,
                                  amount: amount,
                                  reason: reason,
                                )
                              : await _service.addCashToShift(
                                  shiftId: currentShiftId!,
                                  amount: amount,
                                  reason: reason,
                                );
                          if (!mounted) return;
                          setState(() => cashAdjustments.add(adjustment));
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _message(
                            '${isWithdrawal ? 'Pengeluaran' : 'Tambahan'} cash ${money(amount)} dicatat.',
                          );
                        } on PosServiceException catch (e) {
                          if (mounted) _message(e.message);
                          if (dialogContext.mounted) {
                            update(() => submitting = false);
                          }
                        }
                      },
                child: Text(
                  submitting
                      ? 'Menyimpan...'
                      : isWithdrawal
                      ? 'Catat pengeluaran'
                      : 'Tambah cash',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _closeShift() {
    final physicalText = physicalController.text.replaceAll('.', '').trim();
    final physical = int.tryParse(physicalText);
    final expected = cashExpected;
    final difference = (physical ?? 0) - expected;
    final needsDifferenceNote = physical != null && difference != 0;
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
              _summaryRow('Mutasi kas (net)', money(cashAdded)),
              _summaryRow('Cash seharusnya', money(expected), bold: true),
              const SizedBox(height: 13),
              _field(
                'Uang fisik di laci',
                physicalController,
                hint: 'Rp',
                number: true,
                onChanged: (_) => setState(() {}),
              ),
              if (physicalText.isEmpty || physical == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Masukkan uang fisik dengan angka yang valid.',
                    style: TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 8),
              _summaryRow('Selisih', money(difference), bold: true),
              if (needsDifferenceNote) ...[
                const SizedBox(height: 12),
                _field(
                  'Catatan selisih (wajib)',
                  shiftDifferenceNoteController,
                  hint: difference > 0
                      ? 'Contoh: ada uang tambahan dari kasir'
                      : 'Contoh: uang dipakai untuk kebutuhan toko',
                  onChanged: (_) => setState(() {}),
                ),
                if (shiftDifferenceNoteController.text.trim().isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Catatan wajib diisi jika ada selisih.',
                      style: TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ),
              ],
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
                    onPressed:
                        physical == null ||
                            (needsDifferenceNote &&
                                shiftDifferenceNoteController.text
                                    .trim()
                                    .isEmpty)
                        ? null
                        : () => _confirmCloseShiftDialog(physical),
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

  Future<void> _confirmCloseShiftDialog(int physical) async {
    if (physicalController.text.replaceAll('.', '').trim().isEmpty) {
      _message('Uang fisik wajib diisi.');
      return;
    }
    if (currentShiftId == null) {
      _message('Shift tidak ditemukan.');
      return;
    }
    final differenceNote = shiftDifferenceNoteController.text.trim();
    if (physical != cashExpected && differenceNote.isEmpty) {
      _message('Catatan wajib diisi jika ada selisih cash.');
      return;
    }
    var submitting = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !submitting,
          child: AlertDialog(
            backgroundColor: Colors.white,
            title: const Text('Konfirmasi tutup shift?'),
            content: const Text(
              'Shift akan dikunci dan transaksi berikutnya mulai dari antrian 1.',
            ),
            actions: [
              TextButton(
                onPressed: submitting
                    ? null
                    : () => Navigator.pop(dialogContext),
                child: const Text('Kembali'),
              ),
              FilledButton(
                onPressed: submitting
                    ? null
                    : () async {
                        update(() => submitting = true);
                        try {
                          await _service.closeShift(
                            shiftId: currentShiftId!,
                            physicalCash: physical,
                            differenceNote: differenceNote,
                          );
                          await _service.signOut();
                          if (!mounted) return;
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          setState(() {
                            currentProfile = null;
                            isAdmin = false;
                            staffName = '';
                            _clearShiftState();
                            page = PosPage.login;
                          });
                          _message('Shift berhasil ditutup.');
                        } on PosServiceException catch (e) {
                          if (mounted) _message(e.message);
                          if (dialogContext.mounted) {
                            update(() => submitting = false);
                          }
                        }
                      },
                child: Text(submitting ? 'Menutup...' : 'Tutup shift'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showLogoutOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text(
                  'Pilih tindakan',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Logout saja'),
                subtitle: const Text('Shift tetap terbuka'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _logout();
                },
              ),
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Tutup shift & logout'),
                subtitle: const Text('Hitung uang fisik dan tutup shift'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _requestCloseShift();
                },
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
            _summaryRow('Mutasi kas (net)', money(cashAdded)),
            for (final adjustment in cashAdjustments.reversed.take(3))
              _summaryRow(
                '${adjustment.amount < 0 ? 'Keluar' : 'Masuk'} · ${adjustment.reason}',
                money(adjustment.amount.abs()),
              ),
            _wideOutline(
              'Tambah / keluarkan cash',
              Icons.add_card_outlined,
              _addCashDialog,
            ),
            const SizedBox(height: 14),
            _settingsSection(
              title: 'Printer settings',
              icon: Icons.print_outlined,
              subtitle: printMethod == 'system'
                  ? 'Dialog printer sistem'
                  : printerConnected
                  ? 'Bluetooth terhubung'
                  : 'Bluetooth belum terhubung',
              children: [
                DropdownButtonFormField<String>(
                  initialValue: printMethod,
                  decoration: const InputDecoration(labelText: 'Tipe koneksi'),
                  items: [
                    if (!kIsWeb)
                      const DropdownMenuItem(
                        value: 'bluetooth',
                        child: Text('Bluetooth thermal (langsung)'),
                      ),
                    const DropdownMenuItem(
                      value: 'system',
                      child: Text('Dialog sistem / simpan PDF'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => printMethod = value);
                  },
                ),
                if (printMethod == 'system') ...[
                  const SizedBox(height: 6),
                  const Text(
                    'Pilih printer atau simpan PDF melalui dialog cetak sistem.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
                if (printMethod == 'bluetooth' && !kIsWeb) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<PrinterProtocol>(
                    initialValue: printerProtocol,
                    decoration: const InputDecoration(
                      labelText: 'Protokol printer',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: PrinterProtocol.escPos,
                        child: Text('ESC/POS'),
                      ),
                      DropdownMenuItem(
                        value: PrinterProtocol.tspl,
                        child: Text('TSPL'),
                      ),
                      DropdownMenuItem(
                        value: PrinterProtocol.raw,
                        child: Text('Raw text'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null)
                        setState(() => printerProtocol = value);
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int?>(
                    initialValue: printerDpi,
                    decoration: const InputDecoration(
                      labelText: 'DPI printer (untuk gambar / TSPL)',
                    ),
                    items: const [
                      DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Pilih DPI'),
                      ),
                      DropdownMenuItem(value: 203, child: Text('203 DPI')),
                      DropdownMenuItem(value: 300, child: Text('300 DPI')),
                      DropdownMenuItem(value: 600, child: Text('600 DPI')),
                    ],
                    onChanged: (value) => setState(() => printerDpi = value),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final field in [
                        (printerPaperWidthController, 'Kertas · lebar mm'),
                        (printerPaperHeightController, 'Kertas · tinggi mm'),
                        (printerContentWidthController, 'Konten · lebar mm'),
                        (printerContentHeightController, 'Konten · tinggi mm'),
                      ])
                        SizedBox(
                          width: 205,
                          child: TextField(
                            controller: field.$1,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: field.$2,
                              isDense: true,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: printerDirectionDegrees,
                    decoration: const InputDecoration(labelText: 'Arah cetak'),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('0°')),
                      DropdownMenuItem(value: 180, child: Text('180°')),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => printerDirectionDegrees = value);
                      }
                    },
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Protokol dipilih manual; deteksi bahasa printer otomatis belum tersedia. '
                    'DPI harus sesuai spesifikasi printer.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  _wideOutline(
                    'Pilih printer Bluetooth',
                    Icons.bluetooth_searching,
                    _showPrinterPicker,
                  ),
                ],
                const SizedBox(height: 8),
                _wideOutline('Tes cetak', Icons.print_outlined, _printTest),
                const SizedBox(height: 8),
                _wideOutline(
                  'Lihat byte cetak terakhir',
                  Icons.code,
                  _showPrintDebug,
                ),
                if (printerConnected) ...[
                  const SizedBox(height: 8),
                  _wideOutline(
                    'Putuskan printer',
                    Icons.bluetooth_disabled,
                    () async {
                      await _discardPrinterConnection();
                      if (mounted) setState(() {});
                      if (mounted) _message('Printer diputus.');
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            _wideOutline(
              'Logout / tutup shift',
              Icons.logout,
              _showLogoutOptions,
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

  Widget _adminPages() => AdminPages(
    adminName: staffName,
    report: adminReport,
    reportLoading: adminReportLoading,
    selectedDate: adminSelectedDate,
    selectedCashierId: adminSelectedCashierId,
    menus: menus,
    cashiers: cashiers,
    formatCurrency: money,
    onLogout: _logout,
    onLoadReport: _loadAdminReport,
    onSaveMenu: (menu) async {
      try {
        await _service.saveMenu(menu);
        final updatedMenus = await _service.fetchMenus();
        if (!mounted) return false;
        setState(() {
          menus
            ..clear()
            ..addAll(updatedMenus);
        });
        _message(menu.id == null ? 'Menu ditambahkan.' : 'Menu diperbarui.');
        return true;
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
        return false;
      }
    },
    onToggleMenu: (menu) async {
      try {
        await _service.toggleMenuActive(menu);
        final updatedMenus = await _service.fetchMenus();
        if (!mounted) return;
        setState(() {
          menus
            ..clear()
            ..addAll(updatedMenus);
        });
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
      }
    },
    onUploadMenuImage: (bytes, fileName) async {
      try {
        return await _service.uploadMenuImage(bytes: bytes, fileName: fileName);
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
        return null;
      }
    },
    onRegisterCashier: (name, usernameValue, passwordValue) async {
      try {
        await _service.registerCashier(
          name: name,
          username: usernameValue,
          password: passwordValue,
        );
        final updatedCashiers = await _service.fetchCashiers();
        if (!mounted) return false;
        setState(() {
          cashiers
            ..clear()
            ..addAll(updatedCashiers);
        });
        _message('Kasir didaftarkan.');
        return true;
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
        return false;
      }
    },
    onToggleCashier: (cashier) async {
      try {
        await _service.toggleCashierActive(cashier);
        final updatedCashiers = await _service.fetchCashiers();
        if (!mounted) return;
        setState(() {
          cashiers
            ..clear()
            ..addAll(updatedCashiers);
        });
        _message(
          cashier.isActive ? 'Kasir dinonaktifkan.' : 'Kasir diaktifkan.',
        );
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
      }
    },
    onResetPassword: (cashier, newPassword) async {
      try {
        await _service.resetCashierPassword(
          userId: cashier.id,
          password: newPassword,
        );
        if (!mounted) return false;
        _message('Password untuk ${cashier.username} berhasil direset.');
        return true;
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
        return false;
      }
    },
    onUpdateUsername: (cashier, newUsername) async {
      try {
        await _service.updateCashierUsername(
          userId: cashier.id,
          username: newUsername,
        );
        final updatedCashiers = await _service.fetchCashiers();
        if (!mounted) return false;
        setState(() {
          cashiers
            ..clear()
            ..addAll(updatedCashiers);
        });
        _message('Username kasir diubah menjadi $newUsername.');
        return true;
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
        return false;
      }
    },
    onViewTransactions: _showAdminTransactions,
    onForceCloseShift: (shift, physicalCash, differenceNote) async {
      try {
        await _service.closeShift(
          shiftId: shift.id,
          physicalCash: physicalCash,
          differenceNote: differenceNote,
        );
        await _loadAdminReport(adminSelectedDate, adminSelectedCashierId);
        if (mounted) _message('Shift ${shift.cashier} berhasil ditutup admin.');
      } on PosServiceException catch (e) {
        if (mounted) _message(e.message);
      }
    },
    onExport: _exportAdminReport,
  );

  void _showAdminTransactions() {
    final txs = adminReport.transactions;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Transaksi harian'),
        content: SizedBox(
          width: 520,
          child: txs.isEmpty
              ? const Text(
                  'Belum ada transaksi pada filter ini.',
                  style: TextStyle(color: muted),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final sale in txs)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Antrian ${sale.number} · ${sale.customer}'
                          '${sale.cashierName.isEmpty ? '' : ' (${sale.cashierName})'}',
                        ),
                        subtitle: Text(
                          '${sale.method.toUpperCase()}${sale.voided ? ' · VOID' : ''} · '
                          '${sale.items.map((item) => '${item.name} × ${item.quantity}').join(', ')}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(money(sale.total)),
                            if (!sale.voided && sale.id != null)
                              IconButton(
                                tooltip: 'Void transaksi',
                                onPressed: () async {
                                  await _voidSale(sale, returnToAdmin: true);
                                  if (dialogContext.mounted) {
                                    Navigator.pop(dialogContext);
                                    _showAdminTransactions();
                                  }
                                },
                                icon: const Icon(Icons.block_outlined),
                              ),
                          ],
                        ),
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

  void _exportAdminReport() {
    final dateStr =
        '${adminSelectedDate.day.toString().padLeft(2, '0')}/'
        '${adminSelectedDate.month.toString().padLeft(2, '0')}/'
        '${adminSelectedDate.year}';
    final buffer = StringBuffer()
      ..writeln('Tanggal,$dateStr')
      ..writeln('Omzet,${adminReport.revenue}')
      ..writeln('Transaksi,${adminReport.transactionCount}')
      ..writeln('Cash,${adminReport.cashTotal}')
      ..writeln('QRIS,${adminReport.qrisTotal}')
      ..writeln()
      ..writeln(
        'Kasir,Status,Modal Awal,Tambah Cash,Cash Seharusnya,Uang Fisik,Selisih',
      );
    for (final s in adminReport.shifts) {
      buffer.writeln(
        '"${s.cashier.replaceAll('"', '""')}",${s.status},${s.openingCash},'
        '${s.cashAdded},${s.expectedCash},${s.physicalCash ?? ''},${s.difference ?? ''}',
      );
    }
    buffer
      ..writeln()
      ..writeln('Antrian,Kasir,Customer,Metode,Status,Total');
    for (final tx in adminReport.transactions) {
      buffer.writeln(
        '${tx.number},"${tx.cashierName.replaceAll('"', '""')}",'
        '"${tx.customer.replaceAll('"', '""')}",${tx.method},'
        '${tx.voided ? 'void' : 'selesai'},${tx.total}',
      );
    }
    final csv = buffer.toString();

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Ekspor laporan (CSV)'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(
              csv,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tutup'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: csv));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) _message('Laporan CSV disalin ke clipboard.');
            },
            icon: const Icon(Icons.copy, size: 17),
            label: const Text('Salin CSV'),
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
    bool enabled = true,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 12, color: muted)),
      const SizedBox(height: 5),
      TextField(
        controller: controller,
        obscureText: obscure,
        enabled: enabled,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        inputFormatters: number ? [ThousandsSeparatorInputFormatter()] : null,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );

  Widget _primaryButton(String label, IconData icon, VoidCallback? onPressed) =>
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

  Widget _settingsSection({
    required String title,
    required IconData icon,
    required List<Widget> children,
    String? subtitle,
    bool initiallyExpanded = false,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        initiallyExpanded: initiallyExpanded,
        leading: Icon(icon, size: 18, color: blueDark),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: subtitle == null ? null : Text(subtitle),
        children: [const SizedBox(height: 8), ...children],
      ),
    ),
  );

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
}
