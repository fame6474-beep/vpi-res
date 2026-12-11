import 'package:flutter_test/flutter_test.dart';
import 'package:varkala_park/main.dart';

void main() {
  testWidgets('Varkala Park app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const VarkalaParkApp());
    expect(find.textContaining('Varkala Park'), findsWidgets);
  });
}
