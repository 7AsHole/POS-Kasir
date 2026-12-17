import 'package:flutter_test/flutter_test.dart';
import 'package:pos_kasir_stevanfleming/main.dart';

void main() {
  testWidgets('POS app shows the login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const PosKasirApp());

    expect(find.text('Masuk ke POS Kasir'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });
}
