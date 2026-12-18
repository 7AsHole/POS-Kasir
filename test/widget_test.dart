import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_kasir_stevanfleming/admin/admin_pages.dart';
import 'package:pos_kasir_stevanfleming/main.dart';
import 'package:pos_kasir_stevanfleming/models/menu_item.dart';
import 'package:pos_kasir_stevanfleming/models/pos_models.dart';

void main() {
  testWidgets('POS app shows the login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const PosKasirApp());

    expect(find.text('Masuk ke POS Kasir'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets('Login does not bypass authentication when empty', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const PosKasirApp());

    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pump();

    expect(find.text('Masuk ke POS Kasir'), findsOneWidget);
    expect(find.text('Buka shift'), findsNothing);
    expect(find.text('Laporan'), findsNothing);
  });

  testWidgets('AdminPages renders Laporan, Menu, and Kasir tabs cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AdminPages(
          adminName: 'Admin',
          report: const AdminReportData(
            revenue: 0,
            transactionCount: 0,
            cashTotal: 0,
            qrisTotal: 0,
            shifts: [],
            transactions: [],
          ),
          reportLoading: false,
          selectedDate: DateTime(2026, 12, 18),
          selectedCashierId: null,
          menus: [MenuItem('Nasi Goreng', 25000, id: 1)],
          cashiers: const [
            StaffProfile(
              id: 'u1',
              username: 'kasir1',
              name: 'Kasir 1',
              role: 'kasir',
              isActive: true,
            ),
          ],
          formatCurrency: (v) => 'Rp $v',
          onLogout: () async {},
          onLoadReport: (_, _) async {},
          onSaveMenu: (_) async => true,
          onToggleMenu: (_) async {},
          onUploadMenuImage: (_, _) async => null,
          onRegisterCashier: (_, _, _) async => true,
          onToggleCashier: (_) async {},
          onResetPassword: (_, _) async => true,
          onUpdateUsername: (_, _) async => true,
          onViewTransactions: () {},
          onExport: () {},
        ),
      ),
    );

    expect(find.text('Rekap shift'), findsOneWidget);

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Daftar menu'), findsOneWidget);
    expect(find.text('Nasi Goreng'), findsOneWidget);

    await tester.tap(find.text('Kasir'));
    await tester.pumpAndSettle();
    expect(find.text('Daftar kasir'), findsOneWidget);
    expect(find.text('Kasir 1'), findsOneWidget);
  });
}
