import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/main.dart';

void main() {
  testWidgets('App renders splash screen initially', (WidgetTester tester) async {
    await tester.pumpWidget(const SafeCircleApp());
    expect(find.text('SafeCircle'), findsOneWidget);
  });
}
