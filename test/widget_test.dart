import 'package:flutter_test/flutter_test.dart';

import 'package:ping/app.dart';

void main() {
  testWidgets('PingApp renders', (WidgetTester tester) async {
    await tester.pumpWidget(const PingApp());
    // Splash screen shows app title.
    expect(find.text('Ping'), findsOneWidget);
  });
}
