import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/menu_item.dart';
import '../models/pos_models.dart';

class PosServiceException implements Exception {
  const PosServiceException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PosSupabaseService {
  PosSupabaseService({required this.configured});

  final bool configured;

  SupabaseClient get _client {
    if (!configured) {
      throw const PosServiceException(
        'Konfigurasi Supabase belum diatur. Jalankan aplikasi dengan '
        '--dart-define-from-file=supabase.local.json.',
      );
    }
    return Supabase.instance.client;
  }

  Future<StaffProfile?> restoreSession() async {
    if (!configured) return null;
    final session = _client.auth.currentSession;
    final user = _client.auth.currentUser;
    if (session == null || user == null) return null;

    try {
      return await _loadAndVerifyProfile(user.id);
    } on PosServiceException {
      await _safeSignOut();
      rethrow;
    } catch (_) {
      await _safeSignOut();
      return null;
    }
  }

  Future<StaffProfile> signIn({
    required String username,
    required String password,
  }) async {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty || password.isEmpty) {
      throw const PosServiceException('Username dan password wajib diisi.');
    }

    try {
      final res = await _client.auth.signInWithPassword(
        email: '$normalized@pos.local',
        password: password,
      );
      final user = res.user;
      if (user == null) {
        throw const PosServiceException('Login gagal. Coba lagi.');
      }
      return await _loadAndVerifyProfile(user.id);
    } on PosServiceException {
      rethrow;
    } on AuthException catch (e) {
      throw PosServiceException(_friendlyAuthError(e.message));
    } catch (e) {
      throw PosServiceException('Gagal login: $e');
    }
  }

  Future<void> signOut() async {
    if (!configured) return;
    await _safeSignOut();
  }

  Future<void> _safeSignOut() async {
    try {
      await _client.auth.signOut();
    } catch (_) {}
  }

  Future<StaffProfile> _loadAndVerifyProfile(String userId) async {
    try {
      final data = await _client
          .from('profiles')
          .select('id, username, nama, role, is_active')
          .eq('id', userId)
          .maybeSingle();

      if (data == null) {
        await _safeSignOut();
        throw const PosServiceException(
          'Profil pengguna tidak ditemukan di database.',
        );
      }

      final profile = StaffProfile.fromMap(data);
      if (!profile.isActive) {
        await _safeSignOut();
        throw const PosServiceException(
          'Akun Anda nonaktif. Hubungi admin untuk mengaktifkan kembali.',
        );
      }
      return profile;
    } on PosServiceException {
      rethrow;
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal membaca profil: ${e.message}');
    }
  }

  Future<OpenShiftState?> fetchOpenShift(String cashierId) async {
    try {
      final shiftMap = await _client
          .from('shift_kasir')
          .select()
          .eq('kasir_id', cashierId)
          .eq('status', 'open')
          .order('dibuka_pada', ascending: false)
          .limit(1)
          .maybeSingle();

      if (shiftMap == null) return null;
      final shift = ShiftData.fromMap(shiftMap);
      return await _hydrateShift(shift);
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal mengecek shift aktif: ${e.message}');
    }
  }

  Future<OpenShiftState> openShift(int openingCash) async {
    try {
      final result = await _client.rpc(
        'buka_shift',
        params: {'p_modal_awal': openingCash},
      );
      final shift = ShiftData.fromMap(Map<String, dynamic>.from(result as Map));
      return await _hydrateShift(shift);
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal membuka shift: ${e.message}');
    } catch (e) {
      throw PosServiceException('Gagal membuka shift: $e');
    }
  }

  Future<OpenShiftState> _hydrateShift(ShiftData shift) async {
    final txRows = await _client
        .from('transaksi')
        .select(
          'id, request_id, shift_id, kasir_id, customer_id, no_antrian, '
          'total, metode, uang_diterima, kembalian, status, alasan_void, '
          'dibuat_pada, customer(nama), transaksi_detail(*)',
        )
        .eq('shift_id', shift.id)
        .order('no_antrian', ascending: true);

    final sales = (txRows as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(Sale.fromMap)
        .toList();

    List<CashAdjustment> adjustments = const [];
    try {
      final adjRows = await _client
          .from('mutasi_kas')
          .select('id, nominal, alasan, dibuat_pada')
          .eq('shift_id', shift.id)
          .order('dibuat_pada', ascending: true);
      adjustments = (adjRows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(CashAdjustment.fromMap)
          .toList();
    } on PostgrestException {
      // Tabel mutasi_kas mungkin belum dijalankan di Supabase.
      adjustments = const [];
    }

    return OpenShiftState(shift: shift, sales: sales, adjustments: adjustments);
  }

  Future<CashAdjustment> addCashToShift({
    required int shiftId,
    required int amount,
    required String reason,
  }) async {
    try {
      final result = await _client.rpc(
        'tambah_cash_shift',
        params: {
          'p_shift_id': shiftId,
          'p_nominal': amount,
          'p_alasan': reason.trim(),
        },
      );
      return CashAdjustment.fromMap(Map<String, dynamic>.from(result as Map));
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal mencatat tambahan cash: ${e.message}');
    } catch (e) {
      throw PosServiceException('Gagal mencatat tambahan cash: $e');
    }
  }

  Future<CashAdjustment> withdrawCashFromShift({
    required int shiftId,
    required int amount,
    required String reason,
  }) async {
    try {
      final result = await _client.rpc(
        'keluar_cash_shift',
        params: {
          'p_shift_id': shiftId,
          'p_nominal': amount,
          'p_alasan': reason.trim(),
        },
      );
      return CashAdjustment.fromMap(Map<String, dynamic>.from(result as Map));
    } on PostgrestException catch (e) {
      throw PosServiceException(
        'Gagal mencatat pengeluaran cash: ${e.message}',
      );
    } catch (e) {
      throw PosServiceException('Gagal mencatat pengeluaran cash: $e');
    }
  }

  Future<ShiftData> closeShift({
    required int shiftId,
    required int physicalCash,
    required String differenceNote,
  }) async {
    try {
      final result = await _client.rpc(
        'tutup_shift',
        params: {
          'p_shift_id': shiftId,
          'p_uang_fisik': physicalCash,
          'p_catatan_selisih': differenceNote.trim(),
        },
      );
      return ShiftData.fromMap(Map<String, dynamic>.from(result as Map));
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal menutup shift: ${e.message}');
    } catch (e) {
      throw PosServiceException('Gagal menutup shift: $e');
    }
  }

  Future<List<MenuItem>> fetchMenus({bool activeOnly = false}) async {
    try {
      var query = _client
          .from('menu')
          .select('id, nama, harga, deskripsi, gambar_url, is_active');
      if (activeOnly) {
        query = query.eq('is_active', true);
      }
      final rows = await query.order('id', ascending: true);
      return (rows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(MenuItem.fromMap)
          .toList();
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal memuat menu: ${e.message}');
    }
  }

  Future<String> uploadMenuImage({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final cleanedName = fileName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9._-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final ext = cleanedName.contains('.') ? cleanedName.split('.').last : 'png';
    final contentType = switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      _ => 'image/png',
    };
    final path =
        'menu_${DateTime.now().millisecondsSinceEpoch}_${cleanedName.isEmpty ? 'image.$ext' : cleanedName}';
    try {
      await _client.storage
          .from('menu-images')
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: true),
          );
      return _client.storage.from('menu-images').getPublicUrl(path);
    } on StorageException catch (e) {
      throw PosServiceException('Gagal mengunggah gambar: ${e.message}');
    } catch (e) {
      throw PosServiceException('Gagal mengunggah gambar: $e');
    }
  }

  Future<MenuItem> saveMenu(MenuItem menu) async {
    try {
      final payload = {
        'nama': menu.name.trim(),
        'harga': menu.price,
        'deskripsi': menu.description.trim(),
        'gambar_url': menu.imageUrl.trim(),
        'is_active': menu.active,
      };
      final Map<String, dynamic> row;
      if (menu.id == null) {
        row = await _client
            .from('menu')
            .insert(payload)
            .select('id, nama, harga, deskripsi, gambar_url, is_active')
            .single();
      } else {
        row = await _client
            .from('menu')
            .update(payload)
            .eq('id', menu.id!)
            .select('id, nama, harga, deskripsi, gambar_url, is_active')
            .single();
      }
      return MenuItem.fromMap(row);
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal menyimpan menu: ${e.message}');
    }
  }

  Future<MenuItem> toggleMenuActive(MenuItem menu) async {
    if (menu.id == null) {
      throw const PosServiceException('Menu tidak memiliki ID database.');
    }
    try {
      final result = await _client.rpc(
        'set_menu_active',
        params: {'p_menu_id': menu.id!, 'p_is_active': !menu.active},
      );
      return MenuItem.fromMap(Map<String, dynamic>.from(result as Map));
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal mengubah status menu: ${e.message}');
    } catch (e) {
      throw PosServiceException('Gagal mengubah status menu: $e');
    }
  }

  Future<List<CustomerItem>> fetchCustomers() async {
    try {
      final rows = await _client
          .from('customer')
          .select('id, nama')
          .order('nama', ascending: true);
      return (rows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(CustomerItem.fromMap)
          .toList();
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal memuat daftar customer: ${e.message}');
    }
  }

  Future<CustomerItem> createOrGetCustomer(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const PosServiceException('Nama customer tidak boleh kosong.');
    }
    try {
      final existing = await _client
          .from('customer')
          .select('id, nama')
          .ilike('nama', trimmed)
          .maybeSingle();
      if (existing != null) {
        return CustomerItem.fromMap(existing);
      }

      final inserted = await _client
          .from('customer')
          .insert({'nama': trimmed})
          .select('id, nama')
          .single();
      return CustomerItem.fromMap(inserted);
    } on PostgrestException catch (e) {
      // Jika tabrakan unik karena concurrent insert, coba ambil ulang.
      final retry = await _client
          .from('customer')
          .select('id, nama')
          .ilike('nama', trimmed)
          .maybeSingle();
      if (retry != null) {
        return CustomerItem.fromMap(retry);
      }
      throw PosServiceException('Gagal menyimpan customer: ${e.message}');
    }
  }

  Future<Sale> submitTransaction({
    required String requestId,
    required int shiftId,
    int? customerId,
    required String customerName,
    required String method,
    required int cashReceived,
    required List<OrderLine> items,
  }) async {
    if (items.isEmpty) {
      throw const PosServiceException('Keranjang kosong.');
    }
    final payloadItems = items
        .map((line) {
          if (line.menu.id == null) {
            throw PosServiceException(
              'Menu "${line.menu.name}" belum tersinkronisasi dengan database.',
            );
          }
          return {
            'menu_id': line.menu.id,
            'qty': line.qty,
            'note': line.note,
            'tipe_pesanan': line.type,
          };
        })
        .toList(growable: false);

    try {
      final result = await _client.rpc(
        'simpan_transaksi',
        params: {
          'p_request_id': requestId,
          'p_shift_id': shiftId,
          'p_customer_id': customerId,
          'p_metode': method,
          'p_uang_diterima': cashReceived,
          'p_items': payloadItems,
        },
      );

      final map = Map<String, dynamic>.from(result as Map);
      if (customerName.trim().isNotEmpty) {
        map['customer'] = {'nama': customerName.trim()};
      }
      return Sale.fromMap(map);
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal menyimpan transaksi: ${e.message}');
    } catch (e) {
      if (e is PosServiceException) rethrow;
      throw PosServiceException('Gagal menyimpan transaksi: $e');
    }
  }

  Future<void> voidTransaction({
    required int transactionId,
    required String reason,
  }) async {
    try {
      await _client.rpc(
        'void_transaksi',
        params: {'p_transaksi_id': transactionId, 'p_alasan': reason.trim()},
      );
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal melakukan void: ${e.message}');
    } catch (e) {
      throw PosServiceException('Gagal melakukan void: $e');
    }
  }

  Future<List<StaffProfile>> fetchCashiers() async {
    try {
      final rows = await _client
          .from('profiles')
          .select('id, username, nama, role, is_active')
          .eq('role', 'kasir')
          .order('username', ascending: true);
      return (rows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(StaffProfile.fromMap)
          .toList();
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal memuat daftar kasir: ${e.message}');
    }
  }

  Future<void> toggleCashierActive(StaffProfile cashier) async {
    try {
      await _client
          .from('profiles')
          .update({'is_active': !cashier.isActive})
          .eq('id', cashier.id);
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal mengubah status kasir: ${e.message}');
    }
  }

  Future<void> _invokeAdminFunction(
    String functionName, {
    required Map<String, dynamic> body,
    required String fallbackError,
  }) async {
    try {
      final res = await _client.functions.invoke(functionName, body: body);
      _throwIfFunctionError(res, fallback: fallbackError);
    } on FunctionException catch (e) {
      throw PosServiceException(_extractFunctionExceptionMessage(e));
    } catch (e) {
      if (e is PosServiceException) rethrow;
      throw PosServiceException('$fallbackError: $e');
    }
  }

  Future<void> registerCashier({
    required String name,
    required String username,
    required String password,
  }) => _invokeAdminFunction(
    'register-kasir',
    body: {
      'nama': name.trim(),
      'username': username.trim().toLowerCase(),
      'password': password,
    },
    fallbackError: 'Gagal mendaftarkan kasir.',
  );

  Future<void> resetCashierPassword({
    required String userId,
    required String password,
  }) => _invokeAdminFunction(
    'reset-password',
    body: {'user_id': userId, 'password': password},
    fallbackError: 'Gagal mereset password kasir.',
  );

  Future<void> updateCashierUsername({
    required String userId,
    required String username,
  }) => _invokeAdminFunction(
    'update-username',
    body: {'user_id': userId, 'username': username.trim().toLowerCase()},
    fallbackError: 'Gagal mengubah username kasir.',
  );

  Future<AdminReportData> fetchAdminReport({
    required DateTime date,
    String? cashierId,
  }) async {
    // Laporan harian memakai zona waktu WIB (UTC+7).
    final startWibUtc = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).subtract(const Duration(hours: 7));
    final endWibUtc = startWibUtc.add(const Duration(days: 1));
    final startIso = startWibUtc.toIso8601String();
    final endIso = endWibUtc.toIso8601String();

    try {
      final profileRows = await _client.from('profiles').select('id, nama');
      final nameById = <String, String>{
        for (final row
            in (profileRows as List<dynamic>).whereType<Map<String, dynamic>>())
          (row['id'] as String): (row['nama'] as String? ?? ''),
      };

      var shiftQuery = _client
          .from('shift_kasir')
          .select()
          .gte('dibuka_pada', startIso)
          .lt('dibuka_pada', endIso);
      if (cashierId != null && cashierId.isNotEmpty) {
        shiftQuery = shiftQuery.eq('kasir_id', cashierId);
      }
      final shiftRows = await shiftQuery.order('dibuka_pada', ascending: false);
      final shifts = (shiftRows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(ShiftData.fromMap)
          .toList();

      var txQuery = _client
          .from('transaksi')
          .select(
            'id, request_id, shift_id, kasir_id, customer_id, no_antrian, '
            'total, metode, uang_diterima, kembalian, status, alasan_void, '
            'dibuat_pada, customer(nama), transaksi_detail(*)',
          )
          .gte('dibuat_pada', startIso)
          .lt('dibuat_pada', endIso);
      if (cashierId != null && cashierId.isNotEmpty) {
        txQuery = txQuery.eq('kasir_id', cashierId);
      }
      final txRows = await txQuery.order('dibuat_pada', ascending: false);
      final transactions = (txRows as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map((row) {
            final copy = Map<String, dynamic>.from(row);
            final kId = copy['kasir_id'] as String?;
            if (kId != null && nameById.containsKey(kId)) {
              copy['kasir'] = {'nama': nameById[kId]};
            }
            return Sale.fromMap(copy);
          })
          .toList();

      final shiftIds = shifts.map((s) => s.id).toList();
      final addedByShift = <int, int>{};
      if (shiftIds.isNotEmpty) {
        try {
          final mutasiRows = await _client
              .from('mutasi_kas')
              .select('shift_id, nominal')
              .inFilter('shift_id', shiftIds);
          for (final row
              in (mutasiRows as List<dynamic>)
                  .whereType<Map<String, dynamic>>()) {
            final sId = (row['shift_id'] as num?)?.toInt();
            final nominal = (row['nominal'] as num?)?.toInt() ?? 0;
            if (sId != null) {
              addedByShift[sId] = (addedByShift[sId] ?? 0) + nominal;
            }
          }
        } on PostgrestException {
          // Tabel mutasi_kas belum ada di Supabase.
        }
      }

      // Hitung cash sales per shift (termasuk shift yang masih open)
      final cashSalesByShift = <int, int>{};
      if (shiftIds.isNotEmpty) {
        final shiftTxRows = await _client
            .from('transaksi')
            .select('shift_id, total, metode, status')
            .inFilter('shift_id', shiftIds)
            .eq('status', 'selesai')
            .eq('metode', 'cash');
        for (final row
            in (shiftTxRows as List<dynamic>)
                .whereType<Map<String, dynamic>>()) {
          final sId = (row['shift_id'] as num?)?.toInt();
          final total = (row['total'] as num?)?.toInt() ?? 0;
          if (sId != null) {
            cashSalesByShift[sId] = (cashSalesByShift[sId] ?? 0) + total;
          }
        }
      }

      int cashTotal = 0;
      int qrisTotal = 0;
      int validTxCount = 0;
      for (final sale in transactions) {
        if (sale.voided) continue;
        validTxCount++;
        if (sale.method == 'qris') {
          qrisTotal += sale.total;
        } else {
          cashTotal += sale.total;
        }
      }

      final shiftSummaries = shifts.map((shift) {
        final cashAdded = addedByShift[shift.id] ?? 0;
        final computedExpected =
            shift.openingCash + cashAdded + (cashSalesByShift[shift.id] ?? 0);
        final expectedCash = shift.expectedCash ?? computedExpected;
        return AdminShiftSummary(
          id: shift.id,
          cashier: nameById[shift.cashierId] ?? 'Kasir',
          status: shift.status,
          openingCash: shift.openingCash,
          cashAdded: cashAdded,
          expectedCash: expectedCash,
          physicalCash: shift.physicalCash,
          difference: shift.difference,
        );
      }).toList();

      return AdminReportData(
        revenue: cashTotal + qrisTotal,
        transactionCount: validTxCount,
        cashTotal: cashTotal,
        qrisTotal: qrisTotal,
        shifts: shiftSummaries,
        transactions: transactions,
      );
    } on PostgrestException catch (e) {
      throw PosServiceException('Gagal memuat laporan: ${e.message}');
    }
  }

  void _throwIfFunctionError(FunctionResponse res, {required String fallback}) {
    if (res.status >= 400) {
      final data = res.data;
      if (data is Map && data['error'] != null) {
        throw PosServiceException(data['error'].toString());
      }
      throw PosServiceException(fallback);
    }
  }

  String _extractFunctionExceptionMessage(FunctionException e) {
    final details = e.details;
    if (details is Map && details['error'] != null) {
      return details['error'].toString();
    }
    if (details is String && details.isNotEmpty) {
      return details;
    }
    return e.reasonPhrase ?? 'Terjadi kesalahan pada Edge Function.';
  }

  String _friendlyAuthError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid_credentials')) {
      return 'Username atau password salah.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Akun belum terkonfirmasi di Supabase Auth.';
    }
    if (lower.contains('network') || lower.contains('socket')) {
      return 'Tidak dapat terhubung ke server Supabase.';
    }
    return raw;
  }
}
