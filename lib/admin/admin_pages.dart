import 'package:flutter/material.dart';

import '../models/menu_item.dart';

const _blue = Color(0xFF4E83B5);
const _paleBlue = Color(0xFFEAF3FC);
const _ink = Color(0xFF263445);
const _muted = Color(0xFF758395);
const _line = Color(0xFFE2E8EF);

class AdminShiftSummary {
  const AdminShiftSummary({
    required this.cashier,
    required this.openingCash,
    required this.cashAdded,
    required this.expectedCash,
    required this.physicalCash,
    required this.difference,
  });

  final String cashier;
  final int openingCash;
  final int cashAdded;
  final int expectedCash;
  final int physicalCash;
  final int difference;
}

class AdminPages extends StatefulWidget {
  const AdminPages({
    required this.adminName,
    required this.revenue,
    required this.transactionCount,
    required this.cashTotal,
    required this.qrisTotal,
    required this.shifts,
    required this.menus,
    required this.cashiers,
    required this.formatCurrency,
    required this.onLogout,
    required this.onSaveMenu,
    required this.onToggleMenu,
    required this.onRegisterCashier,
    required this.onToggleCashier,
    required this.onResetPassword,
    required this.onViewTransactions,
    required this.onExport,
    super.key,
  });

  final String adminName;
  final int revenue;
  final int transactionCount;
  final int cashTotal;
  final int qrisTotal;
  final List<AdminShiftSummary> shifts;
  final List<MenuItem> menus;
  final List<Map<String, String>> cashiers;
  final String Function(int value) formatCurrency;
  final VoidCallback onLogout;
  final void Function(int? index, MenuItem menu) onSaveMenu;
  final ValueChanged<int> onToggleMenu;
  final void Function(String name, String username, String password)
  onRegisterCashier;
  final ValueChanged<Map<String, String>> onToggleCashier;
  final ValueChanged<String> onResetPassword;
  final VoidCallback onViewTransactions;
  final VoidCallback onExport;

  @override
  State<AdminPages> createState() => _AdminPagesState();
}

class _AdminPagesState extends State<AdminPages> {
  int selectedPage = 0;
  final dateController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    dateController.text =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
  }

  @override
  void dispose() {
    dateController.dispose();
    super.dispose();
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
        const Text(
          'POS Kasir',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        const Spacer(),
        Text(widget.adminName, style: const TextStyle(color: _muted)),
        const SizedBox(width: 14),
        OutlinedButton.icon(
          onPressed: widget.onLogout,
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
          Text(
            label,
            style: TextStyle(
              color: selectedPage == index ? _blue : _ink,
              fontWeight: selectedPage == index
                  ? FontWeight.w700
                  : FontWeight.w500,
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

  Widget _reports() => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _labeledField(
                'Tanggal',
                dateController,
                hint: 'dd/mm/yyyy',
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(child: _CashierFilter()),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: () => setState(() {}),
              child: const Text('Tampilkan'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _metric('Omzet', widget.formatCurrency(widget.revenue)),
            ),
            const SizedBox(width: 10),
            Expanded(child: _metric('Transaksi', '${widget.transactionCount}')),
            const SizedBox(width: 10),
            Expanded(
              child: _metric('Cash', widget.formatCurrency(widget.cashTotal)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _metric('QRIS', widget.formatCurrency(widget.qrisTotal)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'Rekap shift',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        _tableHeader(const [
          'Kasir',
          'Modal awal',
          'Tambah cash',
          'Cash seharusnya',
          'Uang fisik',
          'Selisih',
        ]),
        Expanded(
          child: ListView(
            children: [
              for (final shift in widget.shifts)
                _tableRow([
                  shift.cashier,
                  widget.formatCurrency(shift.openingCash),
                  widget.formatCurrency(shift.cashAdded),
                  widget.formatCurrency(shift.expectedCash),
                  widget.formatCurrency(shift.physicalCash),
                  widget.formatCurrency(shift.difference),
                ]),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 9,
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

  Widget _menuManagement() => _MenuManagement(
    menus: widget.menus,
    formatCurrency: widget.formatCurrency,
    onSave: widget.onSaveMenu,
    onToggle: widget.onToggleMenu,
  );

  Widget _cashierManagement() => _CashierManagement(
    cashiers: widget.cashiers,
    onRegister: widget.onRegisterCashier,
    onToggle: widget.onToggleCashier,
    onResetPassword: widget.onResetPassword,
  );

  Widget _labeledField(
    String label,
    TextEditingController controller, {
    String? hint,
    bool obscure = false,
    bool number = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
      const SizedBox(height: 5),
      TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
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

class _CashierFilter extends StatefulWidget {
  const _CashierFilter();
  @override
  State<_CashierFilter> createState() => _CashierFilterState();
}

class _CashierFilterState extends State<_CashierFilter> {
  String selected = 'Semua kasir';
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: selected,
    decoration: const InputDecoration(labelText: 'Kasir'),
    items: const [
      DropdownMenuItem(value: 'Semua kasir', child: Text('Semua kasir')),
      DropdownMenuItem(value: 'Kasir 1', child: Text('Kasir 1')),
      DropdownMenuItem(value: 'Kasir 2', child: Text('Kasir 2')),
    ],
    onChanged: (value) => setState(() => selected = value ?? selected),
  );
}

class _MenuManagement extends StatefulWidget {
  const _MenuManagement({
    required this.menus,
    required this.formatCurrency,
    required this.onSave,
    required this.onToggle,
  });

  final List<MenuItem> menus;
  final String Function(int value) formatCurrency;
  final void Function(int? index, MenuItem menu) onSave;
  final ValueChanged<int> onToggle;

  @override
  State<_MenuManagement> createState() => _MenuManagementState();
}

class _MenuManagementState extends State<_MenuManagement> {
  final search = TextEditingController();
  final name = TextEditingController();
  final price = TextEditingController();
  final description = TextEditingController();
  int? editingIndex;
  bool active = true;

  @override
  void dispose() {
    search.dispose();
    name.dispose();
    price.dispose();
    description.dispose();
    super.dispose();
  }

  void _edit(int index) {
    final menu = widget.menus[index];
    setState(() {
      editingIndex = index;
      name.text = menu.name;
      price.text = menu.price.toString();
      description.text = menu.description;
      active = menu.active;
    });
  }

  void _clearForm() {
    setState(() {
      editingIndex = null;
      name.clear();
      price.clear();
      description.clear();
      active = true;
    });
  }

  void _save() {
    final menuName = name.text.trim();
    final menuPrice = int.tryParse(price.text.replaceAll('.', ''));
    if (menuName.isEmpty || menuPrice == null || menuPrice < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama dan harga menu harus valid.')),
      );
      return;
    }
    widget.onSave(
      editingIndex,
      MenuItem(
        menuName,
        menuPrice,
        active: active,
        description: description.text.trim(),
      ),
    );
    _clearForm();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final formWidth = constraints.maxWidth < 720 ? 250.0 : 290.0;
        final visibleMenus = widget.menus.indexed.where(
          (entry) =>
              entry.$2.name.toLowerCase().contains(search.text.toLowerCase()),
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
                        for (final entry in visibleMenus)
                          _menuRow(entry.$1, entry.$2),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: formWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    editingIndex == null ? 'Tambah menu' : 'Edit menu',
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
                  DropdownButtonFormField<bool>(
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
                      onPressed: _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Simpan'),
                    ),
                  ),
                  if (editingIndex != null)
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed: _clearForm,
                        child: const Text('Batal edit'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _menuRow(int index, MenuItem menu) => Container(
    padding: const EdgeInsets.symmetric(vertical: 6),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(
      children: [
        Expanded(
          flex: 3,
          child: Text(menu.name, overflow: TextOverflow.ellipsis),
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
          onPressed: () => _edit(index),
          icon: const Icon(Icons.edit_outlined, size: 19),
        ),
        IconButton(
          tooltip: menu.active ? 'Nonaktifkan menu' : 'Aktifkan menu',
          onPressed: () => widget.onToggle(index),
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
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );
}

class _CashierManagement extends StatelessWidget {
  const _CashierManagement({
    required this.cashiers,
    required this.onRegister,
    required this.onToggle,
    required this.onResetPassword,
  });

  final List<Map<String, String>> cashiers;
  final void Function(String name, String username, String password) onRegister;
  final ValueChanged<Map<String, String>> onToggle;
  final ValueChanged<String> onResetPassword;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final formWidth = constraints.maxWidth < 720 ? 260.0 : 300.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Daftar kasir',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  ),
                  const SizedBox(height: 14),
                  _header(['Nama', 'Username', 'Status', 'Aksi']),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final cashier in cashiers)
                          _cashierRow(context, cashier),
                      ],
                    ),
                  ),
                  const Text(
                    'Kelola: reset password, aktifkan / nonaktifkan',
                    style: TextStyle(fontSize: 12, color: _muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: formWidth,
              child: _RegisterCashier(onRegister: onRegister),
            ),
          ],
        );
      },
    ),
  );

  Widget _cashierRow(BuildContext context, Map<String, String> cashier) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            Expanded(flex: 2, child: Text(cashier['name'] ?? '')),
            Expanded(child: Text(cashier['username'] ?? '')),
            Expanded(
              child: Text(
                cashier['status'] ?? '',
                style: TextStyle(
                  color: cashier['status'] == 'Aktif'
                      ? Colors.green.shade700
                      : _muted,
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

  Future<void> _manage(
    BuildContext context,
    Map<String, String> cashier,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(cashier['name'] ?? 'Kasir'),
        content: Text('Username: ${cashier['username'] ?? ''}'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              onResetPassword(cashier['username'] ?? '');
            },
            child: const Text('Reset password'),
          ),
          OutlinedButton(
            onPressed: () {
              onToggle(cashier);
              Navigator.pop(dialogContext);
            },
            child: Text(
              cashier['status'] == 'Aktif' ? 'Nonaktifkan' : 'Aktifkan',
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Selesai'),
          ),
        ],
      ),
    );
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
  final void Function(String name, String username, String password) onRegister;
  @override
  State<_RegisterCashier> createState() => _RegisterCashierState();
}

class _RegisterCashierState extends State<_RegisterCashier> {
  final name = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    username.dispose();
    password.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  void _register() {
    if (name.text.trim().isEmpty ||
        username.text.trim().isEmpty ||
        password.text.length < 8 ||
        password.text != confirmPassword.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Periksa nama, username, dan password.')),
      );
      return;
    }
    widget.onRegister(name.text.trim(), username.text.trim(), password.text);
    name.clear();
    username.clear();
    password.clear();
    confirmPassword.clear();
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
          onPressed: _register,
          icon: const Icon(Icons.person_add_alt_1, size: 18),
          label: const Text('Daftarkan'),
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
