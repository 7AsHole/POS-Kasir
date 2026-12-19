import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/menu_item.dart';
import '../models/pos_models.dart';
import '../utils/image_compressor.dart';
import '../utils/number_input_formatter.dart';

const _blue = Color(0xFF4E83B5);
const _paleBlue = Color(0xFFEAF3FC);
const _ink = Color(0xFF263445);
const _muted = Color(0xFF758395);
const _line = Color(0xFFE2E8EF);

class AdminPages extends StatefulWidget {
  const AdminPages({
    required this.adminName,
    required this.report,
    required this.reportLoading,
    required this.selectedDate,
    required this.selectedCashierId,
    required this.menus,
    required this.cashiers,
    required this.formatCurrency,
    required this.onLogout,
    required this.onLoadReport,
    required this.onSaveMenu,
    required this.onToggleMenu,
    required this.onUploadMenuImage,
    required this.onRegisterCashier,
    required this.onToggleCashier,
    required this.onResetPassword,
    required this.onUpdateUsername,
    required this.onViewTransactions,
    required this.onForceCloseShift,
    required this.onExport,
    super.key,
  });

  final String adminName;
  final AdminReportData report;
  final bool reportLoading;
  final DateTime selectedDate;
  final String? selectedCashierId;
  final List<MenuItem> menus;
  final List<StaffProfile> cashiers;
  final String Function(int value) formatCurrency;
  final Future<void> Function() onLogout;
  final Future<void> Function(DateTime date, String? cashierId) onLoadReport;
  final Future<bool> Function(MenuItem menu) onSaveMenu;
  final Future<void> Function(MenuItem menu) onToggleMenu;
  final Future<String?> Function(Uint8List bytes, String fileName)
  onUploadMenuImage;
  final Future<bool> Function(String name, String username, String password)
  onRegisterCashier;
  final Future<void> Function(StaffProfile cashier) onToggleCashier;
  final Future<bool> Function(StaffProfile cashier, String newPassword)
  onResetPassword;
  final Future<bool> Function(StaffProfile cashier, String newUsername)
  onUpdateUsername;
  final VoidCallback onViewTransactions;
  final Future<void> Function(
    AdminShiftSummary shift,
    int physicalCash,
    String differenceNote,
  )
  onForceCloseShift;
  final VoidCallback onExport;

  @override
  State<AdminPages> createState() => _AdminPagesState();
}

class _AdminPagesState extends State<AdminPages> {
  int selectedPage = 0;
  final dateController = TextEditingController();
  late String? _cashierFilterId;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    _cashierFilterId = widget.selectedCashierId;
    dateController.text = _formatDate(widget.selectedDate);
  }

  @override
  void didUpdateWidget(covariant AdminPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedDate != widget.selectedDate) {
      dateController.text = _formatDate(widget.selectedDate);
    }
    if (oldWidget.selectedCashierId != widget.selectedCashierId) {
      _cashierFilterId = widget.selectedCashierId;
    }
  }

  @override
  void dispose() {
    dateController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.year}';

  DateTime? _parseDate(String text) {
    final parts = text.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31 || year < 2000) {
      return null;
    }
    final parsed = DateTime(year, month, day);
    if (parsed.day != day || parsed.month != month || parsed.year != year) {
      return null;
    }
    return parsed;
  }

  Future<void> _pickDate() async {
    final initial = _parseDate(dateController.text) ?? widget.selectedDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    dateController.text = _formatDate(picked);
    await widget.onLoadReport(picked, _cashierFilterId);
  }

  Future<void> _applyFilter() async {
    final parsed = _parseDate(dateController.text);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Format tanggal harus dd/mm/yyyy.')),
      );
      return;
    }
    await widget.onLoadReport(parsed, _cashierFilterId);
  }

  Future<void> _forceCloseShift(AdminShiftSummary shift) async {
    final physicalController = TextEditingController();
    final noteController = TextEditingController();
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final physical = int.tryParse(
            physicalController.text.replaceAll('.', '').trim(),
          );
          final difference =
              (physical ?? shift.expectedCash) - shift.expectedCash;
          final needsNote = physical != null && difference != 0;
          return AlertDialog(
            backgroundColor: Colors.white,
            scrollable: true,
            title: Text('Tutup shift ${shift.cashier}?'),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cash seharusnya: ${widget.formatCurrency(shift.expectedCash)}',
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: physicalController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    onChanged: (_) => update(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Uang fisik di laci',
                    ),
                  ),
                  if (physical != null) ...[
                    const SizedBox(height: 8),
                    Text('Selisih: ${widget.formatCurrency(difference)}'),
                  ],
                  if (needsNote) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteController,
                      minLines: 2,
                      maxLines: 4,
                      onChanged: (_) => update(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Catatan selisih (wajib)',
                        hintText: 'Jelaskan selisih cash',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed:
                    physical == null ||
                        physical < 0 ||
                        (needsNote && noteController.text.trim().isEmpty)
                    ? null
                    : () => Navigator.pop(dialogContext, (
                        physical,
                        noteController.text.trim(),
                      )),
                child: const Text('Konfirmasi'),
              ),
            ],
          );
        },
      ),
    );
    physicalController.dispose();
    noteController.dispose();
    if (result == null) return;
    await widget.onForceCloseShift(shift, result.$1, result.$2);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Column(
        children: [
          _header(),
          Expanded(
            child: Row(
              children: [
                _navigation(),
                Expanded(child: _content()),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _header() => Container(
    height: 62,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        Image.asset(
          'assets/branding/notaku_mark.png',
          width: 30,
          height: 30,
          fit: BoxFit.contain,
          semanticLabel: 'NotaKu',
        ),
        const SizedBox(width: 8),
        const Text(
          'NotaKu POS Kasir',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        const Spacer(),
        Text(widget.adminName, style: const TextStyle(color: _muted)),
        const SizedBox(width: 14),
        OutlinedButton.icon(
          onPressed: _loggingOut
              ? null
              : () async {
                  setState(() => _loggingOut = true);
                  try {
                    await widget.onLogout();
                  } finally {
                    if (mounted) setState(() => _loggingOut = false);
                  }
                },
          icon: const Icon(Icons.logout, size: 16),
          label: const Text('Logout'),
        ),
      ],
    ),
  );

  Widget _navigation() => Container(
    width: 138,
    decoration: const BoxDecoration(
      border: Border(right: BorderSide(color: _line)),
    ),
    child: Column(
      children: [
        _navItem('Laporan', Icons.bar_chart_outlined, 0),
        _navItem('Menu', Icons.restaurant_menu_outlined, 1),
        _navItem('Kasir', Icons.people_outline, 2),
      ],
    ),
  );

  Widget _navItem(String label, IconData icon, int index) => InkWell(
    onTap: () => setState(() => selectedPage = index),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
      color: selectedPage == index ? _paleBlue : Colors.white,
      child: Row(
        children: [
          Icon(icon, size: 18, color: selectedPage == index ? _blue : _muted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selectedPage == index ? _blue : _ink,
                fontWeight: selectedPage == index
                    ? FontWeight.w700
                    : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _content() => switch (selectedPage) {
    0 => _reports(),
    1 => _menuManagement(),
    _ => _cashierManagement(),
  };

  Widget _reports() => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 760;
      final activeCashierValue =
          widget.cashiers.any((cashier) => cashier.id == _cashierFilterId)
          ? _cashierFilterId
          : null;
      final dateField = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Tanggal', style: TextStyle(fontSize: 12, color: _muted)),
          const SizedBox(height: 5),
          TextField(
            controller: dateController,
            decoration: InputDecoration(
              hintText: 'dd/mm/yyyy',
              suffixIcon: IconButton(
                tooltip: 'Pilih tanggal',
                onPressed: widget.reportLoading ? null : _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
              ),
            ),
          ),
        ],
      );
      final cashierField = DropdownButtonFormField<String?>(
        initialValue: activeCashierValue,
        decoration: const InputDecoration(labelText: 'Kasir'),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('Semua kasir'),
          ),
          for (final cashier in widget.cashiers)
            DropdownMenuItem<String?>(
              value: cashier.id,
              child: Text(cashier.name),
            ),
        ],
        onChanged: (value) => setState(() => _cashierFilterId = value),
      );
      final applyButton = SizedBox(
        height: 48,
        child: FilledButton(
          onPressed: widget.reportLoading ? null : _applyFilter,
          child: widget.reportLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Tampilkan'),
        ),
      );
      final metrics = [
        _metric('Omzet', widget.formatCurrency(widget.report.revenue)),
        _metric('Transaksi', '${widget.report.transactionCount}'),
        _metric('Cash', widget.formatCurrency(widget.report.cashTotal)),
        _metric('QRIS', widget.formatCurrency(widget.report.qrisTotal)),
      ];
      final table = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: compact ? 760 : constraints.maxWidth - 36,
          child: Column(
            children: [
              _tableHeader(const [
                'Kasir',
                'Modal awal',
                'Mutasi kas net',
                'Cash seharusnya',
                'Uang fisik',
                'Selisih',
              ]),
              if (widget.report.shifts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    'Belum ada data shift pada filter ini.',
                    style: TextStyle(color: _muted),
                  ),
                )
              else
                for (final shift in widget.report.shifts)
                  _tableRow([
                    shift.status == 'open'
                        ? '${shift.cashier} (Open)'
                        : shift.cashier,
                    widget.formatCurrency(shift.openingCash),
                    widget.formatCurrency(shift.cashAdded),
                    widget.formatCurrency(shift.expectedCash),
                    shift.physicalCash == null
                        ? '—'
                        : widget.formatCurrency(shift.physicalCash!),
                    shift.difference == null
                        ? '—'
                        : widget.formatCurrency(shift.difference!),
                  ]),
            ],
          ),
        ),
      );

      return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (compact) ...[
              dateField,
              const SizedBox(height: 10),
              cashierField,
              const SizedBox(height: 10),
              SizedBox(width: double.infinity, child: applyButton),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: dateField),
                  const SizedBox(width: 12),
                  Expanded(child: cashierField),
                  const SizedBox(width: 12),
                  applyButton,
                ],
              ),
            const SizedBox(height: 14),
            if (compact)
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final metric in metrics)
                    SizedBox(
                      width: (constraints.maxWidth - 54) / 2,
                      child: metric,
                    ),
                ],
              )
            else
              Row(
                children: [
                  for (var index = 0; index < metrics.length; index++) ...[
                    if (index > 0) const SizedBox(width: 10),
                    Expanded(child: metrics[index]),
                  ],
                ],
              ),
            const SizedBox(height: 16),
            const Text(
              'Rekap shift',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            table,
            const SizedBox(height: 10),
            if (widget.report.shifts.any((shift) => shift.status == 'open'))
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final shift in widget.report.shifts.where(
                    (shift) => shift.status == 'open',
                  ))
                    OutlinedButton.icon(
                      onPressed: widget.reportLoading
                          ? null
                          : () => _forceCloseShift(shift),
                      icon: const Icon(Icons.lock_outline, size: 16),
                      label: Text('Tutup shift ${shift.cashier}'),
                    ),
                ],
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 9,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: widget.onViewTransactions,
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Lihat transaksi'),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onExport,
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Ekspor'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );

  Widget _menuManagement() => _MenuManagement(
    menus: widget.menus,
    formatCurrency: widget.formatCurrency,
    onSave: widget.onSaveMenu,
    onToggle: widget.onToggleMenu,
    onUploadImage: widget.onUploadMenuImage,
  );

  Widget _cashierManagement() => _CashierManagement(
    cashiers: widget.cashiers,
    onRegister: widget.onRegisterCashier,
    onToggle: widget.onToggleCashier,
    onResetPassword: widget.onResetPassword,
    onUpdateUsername: widget.onUpdateUsername,
  );

  Widget _metric(String label, String value) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      border: Border.all(color: _line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: _muted)),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );

  Widget _tableHeader(List<String> labels) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            flex: i == 0 ? 3 : 2,
            child: Text(
              labels[i],
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11),
            ),
          ),
      ],
    ),
  );

  Widget _tableRow(List<String> values) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            flex: i == 0 ? 3 : 2,
            child: Text(values[i], style: const TextStyle(fontSize: 11)),
          ),
      ],
    ),
  );
}

class _MenuManagement extends StatefulWidget {
  const _MenuManagement({
    required this.menus,
    required this.formatCurrency,
    required this.onSave,
    required this.onToggle,
    required this.onUploadImage,
  });

  final List<MenuItem> menus;
  final String Function(int value) formatCurrency;
  final Future<bool> Function(MenuItem menu) onSave;
  final Future<void> Function(MenuItem menu) onToggle;
  final Future<String?> Function(Uint8List bytes, String fileName)
  onUploadImage;

  @override
  State<_MenuManagement> createState() => _MenuManagementState();
}

class _MenuManagementState extends State<_MenuManagement> {
  final search = TextEditingController();
  final name = TextEditingController();
  final price = TextEditingController();
  final description = TextEditingController();
  final imageUrl = TextEditingController();
  int? editingId;
  bool editing = false;
  bool active = true;
  bool saving = false;
  bool uploadingImage = false;

  @override
  void dispose() {
    search.dispose();
    name.dispose();
    price.dispose();
    description.dispose();
    imageUrl.dispose();
    super.dispose();
  }

  void _edit(MenuItem menu) {
    setState(() {
      editing = true;
      editingId = menu.id;
      name.text = menu.name;
      price.text = menu.price.toString();
      description.text = menu.description;
      imageUrl.text = menu.imageUrl;
      active = menu.active;
    });
  }

  void _clearForm() {
    setState(() {
      editing = false;
      editingId = null;
      name.clear();
      price.clear();
      description.clear();
      imageUrl.clear();
      active = true;
    });
  }

  Future<void> _pickAndUploadImage() async {
    setState(() => uploadingImage = true);
    try {
      final isMobile =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);
      Uint8List bytes;
      String fileName;
      if (isMobile) {
        final source = await showModalBottomSheet<ImageSource>(
          context: context,
          builder: (context) => SafeArea(
            child: Wrap(
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Pilih dari galeri'),
                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),
                ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Gunakan kamera'),
                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),
              ],
            ),
          ),
        );
        if (source == null) return;
        final picked = await ImagePicker().pickImage(source: source);
        if (picked == null) return;
        bytes = await picked.readAsBytes();
        fileName = picked.name;
      } else {
        final picked = await FilePicker.pickFile(type: FileType.image);
        if (picked == null) return;
        bytes = await picked.readAsBytes();
        fileName = picked.name;
      }
      final originalSize = bytes.lengthInBytes;
      if (originalSize > maxMenuImageBytes) {
        bytes = await compute(compressMenuImage, bytes);
        fileName = '${fileName.replaceFirst(RegExp(r'\.[^.]*$'), '')}.jpg';
        if (mounted) {
          final originalMb = (originalSize / (1024 * 1024)).toStringAsFixed(1);
          final compressedMb = (bytes.lengthInBytes / (1024 * 1024))
              .toStringAsFixed(1);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Gambar otomatis dikompres: $originalMb MB → $compressedMb MB.',
              ),
            ),
          );
        }
      }
      final url = await widget.onUploadImage(bytes, fileName);
      if (url != null && mounted) {
        setState(() => imageUrl.text = url);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal memilih gambar: $e')));
      }
    } finally {
      if (mounted) setState(() => uploadingImage = false);
    }
  }

  Future<void> _save() async {
    final menuName = name.text.trim();
    final menuPrice = int.tryParse(price.text.replaceAll('.', ''));
    if (menuName.isEmpty || menuPrice == null || menuPrice < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama dan harga menu harus valid.')),
      );
      return;
    }
    setState(() => saving = true);
    try {
      final ok = await widget.onSave(
        MenuItem(
          menuName,
          menuPrice,
          id: editingId,
          active: active,
          description: description.text.trim(),
          imageUrl: imageUrl.text.trim(),
        ),
      );
      if (ok && mounted) {
        _clearForm();
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final formWidth = constraints.maxWidth < 720 ? 250.0 : 290.0;
        final visibleMenus = widget.menus.where(
          (menu) => menu.name.toLowerCase().contains(search.text.toLowerCase()),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Daftar menu',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Cari nama menu',
                    ),
                  ),
                  const SizedBox(height: 10),
                  _header(['Nama', 'Harga', 'Status', 'Aksi']),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final menu in visibleMenus) _menuRow(menu),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: formWidth,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      editing ? 'Edit menu' : 'Tambah menu',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _input('Nama menu', name, 'Nama'),
                    const SizedBox(height: 9),
                    _input('Harga', price, 'Rp', number: true),
                    const SizedBox(height: 9),
                    _input('Deskripsi', description, 'Opsional'),
                    const SizedBox(height: 9),
                    const Text(
                      'Gambar menu',
                      style: TextStyle(fontSize: 12, color: _muted),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        _MenuThumbnail(url: imageUrl.text.trim(), size: 52),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: (saving || uploadingImage)
                                ? null
                                : _pickAndUploadImage,
                            icon: const Icon(Icons.image_outlined, size: 17),
                            label: Text(
                              uploadingImage ? 'Mengunggah...' : 'Pilih gambar',
                            ),
                          ),
                        ),
                        if (imageUrl.text.trim().isNotEmpty)
                          IconButton(
                            tooltip: 'Hapus gambar',
                            onPressed: saving
                                ? null
                                : () => setState(() => imageUrl.clear()),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    TextField(
                      controller: imageUrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'URL gambar (opsional)',
                      ),
                    ),
                    const SizedBox(height: 9),
                    DropdownButtonFormField<bool>(
                      key: ValueKey('status-$editingId-$active'),
                      initialValue: active,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(value: true, child: Text('Aktif')),
                        DropdownMenuItem(value: false, child: Text('Nonaktif')),
                      ],
                      onChanged: (value) =>
                          setState(() => active = value ?? active),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: (saving || uploadingImage) ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(saving ? 'Menyimpan...' : 'Simpan'),
                      ),
                    ),
                    if (editing)
                      SizedBox(
                        width: double.infinity,
                        child: TextButton(
                          onPressed: saving ? null : _clearForm,
                          child: const Text('Batal edit'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _menuRow(MenuItem menu) => Container(
    padding: const EdgeInsets.symmetric(vertical: 6),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        Expanded(
          flex: 3,
          child: Row(
            children: [
              _MenuThumbnail(url: menu.imageUrl, size: 34),
              const SizedBox(width: 8),
              Expanded(child: Text(menu.name, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
        Expanded(flex: 2, child: Text(widget.formatCurrency(menu.price))),
        Expanded(
          flex: 2,
          child: Text(
            menu.active ? 'Aktif' : 'Nonaktif',
            style: TextStyle(
              color: menu.active ? Colors.green.shade700 : _muted,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Edit menu',
          onPressed: () => _edit(menu),
          icon: const Icon(Icons.edit_outlined, size: 19),
        ),
        IconButton(
          tooltip: menu.active ? 'Nonaktifkan menu' : 'Aktifkan menu',
          onPressed: () => widget.onToggle(menu),
          icon: Icon(
            menu.active
                ? Icons.pause_circle_outline
                : Icons.play_circle_outline,
            size: 19,
          ),
        ),
      ],
    ),
  );

  Widget _header(List<String> labels) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            flex: i == 0 ? 3 : 2,
            child: Text(
              labels[i],
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
            ),
          ),
      ],
    ),
  );

  Widget _input(
    String label,
    TextEditingController controller,
    String hint, {
    bool number = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
      const SizedBox(height: 5),
      TextField(
        controller: controller,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        inputFormatters: number ? [ThousandsSeparatorInputFormatter()] : null,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );
}

class _MenuThumbnail extends StatelessWidget {
  const _MenuThumbnail({required this.url, required this.size});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: Container(
      width: size,
      height: size,
      color: const Color(0xFFF3F6FA),
      child: url.isEmpty
          ? Icon(Icons.fastfood_outlined, size: size * 0.48, color: _muted)
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Icon(
                Icons.broken_image_outlined,
                size: size * 0.48,
                color: _muted,
              ),
            ),
    ),
  );
}

class _CashierManagement extends StatelessWidget {
  const _CashierManagement({
    required this.cashiers,
    required this.onRegister,
    required this.onToggle,
    required this.onResetPassword,
    required this.onUpdateUsername,
  });

  final List<StaffProfile> cashiers;
  final Future<bool> Function(String name, String username, String password)
  onRegister;
  final Future<void> Function(StaffProfile cashier) onToggle;
  final Future<bool> Function(StaffProfile cashier, String newPassword)
  onResetPassword;
  final Future<bool> Function(StaffProfile cashier, String newUsername)
  onUpdateUsername;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final formWidth = compact ? constraints.maxWidth : 300.0;
        final cashierHeader = _header(['Nama', 'Username', 'Status', 'Aksi']);
        final cashierRows = [
          for (final cashier in cashiers) _cashierRow(context, cashier),
        ];
        final cashierTable = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: compact ? 600 : constraints.maxWidth - formWidth - 36,
            child: Column(
              children: [
                cashierHeader,
                if (cashiers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Belum ada akun kasir.',
                      style: TextStyle(color: _muted),
                    ),
                  )
                else if (compact)
                  ...cashierRows
                else
                  Expanded(
                    child: ListView.builder(
                      primary: false,
                      itemCount: cashiers.length,
                      itemBuilder: (context, index) => cashierRows[index],
                    ),
                  ),
              ],
            ),
          ),
        );
        final cashierList = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Daftar kasir',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            const SizedBox(height: 14),
            if (compact) cashierTable else Expanded(child: cashierTable),
            const SizedBox(height: 8),
            const Text(
              'Kelola: ubah username, reset password, aktifkan / nonaktifkan',
              style: TextStyle(fontSize: 12, color: _muted),
            ),
          ],
        );
        final registerFormContent = _RegisterCashier(onRegister: onRegister);
        final registerForm = SizedBox(
          width: formWidth,
          child: registerFormContent,
        );

        if (compact) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cashierList,
                const SizedBox(height: 24),
                const Divider(),
                registerForm,
              ],
            ),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cashierList),
            const SizedBox(width: 18),
            SizedBox(
              width: formWidth,
              height: constraints.maxHeight,
              child: SingleChildScrollView(child: registerFormContent),
            ),
          ],
        );
      },
    ),
  );

  Widget _cashierRow(BuildContext context, StaffProfile cashier) => Container(
    padding: const EdgeInsets.symmetric(vertical: 7),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        Expanded(flex: 2, child: Text(cashier.name)),
        Expanded(child: Text(cashier.username)),
        Expanded(
          child: Text(
            cashier.isActive ? 'Aktif' : 'Nonaktif',
            style: TextStyle(
              color: cashier.isActive ? Colors.green.shade700 : _muted,
            ),
          ),
        ),
        OutlinedButton(
          onPressed: () => _manage(context, cashier),
          child: const Text('Kelola'),
        ),
      ],
    ),
  );

  Future<void> _manage(BuildContext context, StaffProfile cashier) async {
    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text(cashier.name),
          content: Text('Username: ${cashier.username}'),
          actions: [
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      Navigator.pop(dialogContext);
                      _showUpdateUsernameDialog(context, cashier);
                    },
              child: const Text('Ubah username'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      Navigator.pop(dialogContext);
                      _showResetPasswordDialog(context, cashier);
                    },
              child: const Text('Reset password'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      update(() => busy = true);
                      await onToggle(cashier);
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                    },
              child: Text(cashier.isActive ? 'Nonaktifkan' : 'Aktifkan'),
            ),
            FilledButton(
              onPressed: busy ? null : () => Navigator.pop(dialogContext),
              child: const Text('Selesai'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showUpdateUsernameDialog(
    BuildContext context,
    StaffProfile cashier,
  ) async {
    final username = TextEditingController(text: cashier.username);
    var submitting = false;
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !submitting,
          child: AlertDialog(
            backgroundColor: Colors.white,
            title: Text('Ubah username · ${cashier.name}'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: username,
                    decoration: const InputDecoration(
                      labelText: 'Username baru',
                      hintText: 'contoh: kasir3',
                    ),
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
                    : () => Navigator.pop(dialogContext),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: submitting
                    ? null
                    : () async {
                        final trimmed = username.text.trim().toLowerCase();
                        if (trimmed.isEmpty ||
                            !RegExp(r'^[a-z0-9._-]+$').hasMatch(trimmed)) {
                          update(
                            () => errorText = 'Username hanya boleh huruf kecil, angka, titik, _, atau -.',
                          );
                          return;
                        }
                        update(() {
                          submitting = true;
                          errorText = null;
                        });
                        final ok = await onUpdateUsername(cashier, trimmed);
                        if (ok && dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        } else if (dialogContext.mounted) {
                          update(() => submitting = false);
                        }
                      },
                child: Text(submitting ? 'Menyimpan...' : 'Simpan username'),
              ),
            ],
          ),
        ),
      ),
    );

    username.dispose();
  }

  Future<void> _showResetPasswordDialog(
    BuildContext context,
    StaffProfile cashier,
  ) async {
    final password = TextEditingController();
    final confirm = TextEditingController();
    var submitting = false;
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !submitting,
          child: AlertDialog(
            backgroundColor: Colors.white,
            title: Text('Reset password · ${cashier.username}'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password baru',
                      hintText: 'Minimal 8 karakter',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirm,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Ulangi password baru',
                      hintText: 'Sama seperti di atas',
                    ),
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
                    : () => Navigator.pop(dialogContext),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: submitting
                    ? null
                    : () async {
                        if (password.text.length < 8) {
                          update(
                            () => errorText = 'Password minimal 8 karakter.',
                          );
                          return;
                        }
                        if (password.text != confirm.text) {
                          update(
                            () =>
                                errorText = 'Konfirmasi password tidak cocok.',
                          );
                          return;
                        }
                        update(() {
                          submitting = true;
                          errorText = null;
                        });
                        final ok = await onResetPassword(
                          cashier,
                          password.text,
                        );
                        if (ok && dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        } else if (dialogContext.mounted) {
                          update(() => submitting = false);
                        }
                      },
                child: Text(submitting ? 'Menyimpan...' : 'Simpan password'),
              ),
            ],
          ),
        ),
      ),
    );

    password.dispose();
    confirm.dispose();
  }

  Widget _header(List<String> labels) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            flex: i == 0 ? 2 : 1,
            child: Text(
              labels[i],
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
            ),
          ),
      ],
    ),
  );
}

class _RegisterCashier extends StatefulWidget {
  const _RegisterCashier({required this.onRegister});
  final Future<bool> Function(String name, String username, String password)
  onRegister;
  @override
  State<_RegisterCashier> createState() => _RegisterCashierState();
}

class _RegisterCashierState extends State<_RegisterCashier> {
  final name = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();
  bool submitting = false;

  @override
  void dispose() {
    name.dispose();
    username.dispose();
    password.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (name.text.trim().isEmpty ||
        username.text.trim().isEmpty ||
        password.text.length < 8 ||
        password.text != confirmPassword.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Periksa nama, username, dan password.')),
      );
      return;
    }
    setState(() => submitting = true);
    try {
      final ok = await widget.onRegister(
        name.text.trim(),
        username.text.trim(),
        password.text,
      );
      if (ok && mounted) {
        name.clear();
        username.clear();
        password.clear();
        confirmPassword.clear();
      }
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Daftarkan kasir',
        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
      ),
      const SizedBox(height: 10),
      _input('Nama lengkap', name, 'Nama'),
      const SizedBox(height: 9),
      _input('Username (ID login)', username, 'contoh: kasir3'),
      const SizedBox(height: 9),
      _input('Password awal', password, 'Minimal 8 karakter', obscure: true),
      const SizedBox(height: 9),
      _input(
        'Ulangi password',
        confirmPassword,
        'Sama seperti di atas',
        obscure: true,
      ),
      const SizedBox(height: 13),
      SizedBox(
        width: double.infinity,
        height: 44,
        child: FilledButton.icon(
          onPressed: submitting ? null : _register,
          icon: const Icon(Icons.person_add_alt_1, size: 18),
          label: Text(submitting ? 'Mendaftarkan...' : 'Daftarkan'),
        ),
      ),
    ],
  );

  Widget _input(
    String label,
    TextEditingController controller,
    String hint, {
    bool obscure = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
      const SizedBox(height: 5),
      TextField(
        controller: controller,
        obscureText: obscure,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );
}
