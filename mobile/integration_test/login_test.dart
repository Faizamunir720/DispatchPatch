import 'package:integration_test/integration_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dispatchpatch/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('supervisor reaches live dashboard', (t) async {
    app.main();
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('U-SUP'));
    await t.tap(find.text('U-SUP'));
    await t.pump();
    await t.tap(find.text('Sign in'));
    for (int i = 0; i < 30 && find.text('Overview').evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('PARCELS THIS SHIFT'), findsOneWidget);
  });
}
