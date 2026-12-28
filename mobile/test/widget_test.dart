import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dispatchpatch/main.dart';
import 'package:dispatchpatch/domain/models.dart';

void main() {
  test('PKT and empty denominator', () {
    expect(clock(725), '12:05');
    expect(ratio(0, 0), 'N/A');
    expect(ratio(4, 5), '80%  ·  4/5');
  });
  testWidgets('login rejects blank credentials', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(const ProviderScope(child: Dispatch()));
    await t.pumpAndSettle();
    if (const String.fromEnvironment('API_URL').startsWith('https://')) {
      expect(find.text('Connection settings'), findsNothing);
      expect(find.text('Server address'), findsNothing);
      expect(find.byType(TextFormField), findsNWidgets(2));
    }
    await t.tap(find.text('Sign in'));
    await t.pump();
    expect(find.text('Required'), findsNWidgets(2));
  });
}
