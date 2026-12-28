import 'package:dispatchpatch/application/session.dart';
import 'package:dispatchpatch/domain/models.dart';
import 'package:dispatchpatch/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class DemoSession extends Session {
  DemoSession(this.actor);
  final String actor;
  @override
  Ui build() => Ui(
    Snapshot({
      'actor': actor,
      'now': 725,
      'revision': 1,
      'agent': 'TEST ADAPTER',
      'inbox': <String, dynamic>{},
      'cases': <String, dynamic>{},
      'fleet': <String, dynamic>{
        for (int i = 1; i <= 4; i++)
          'R0$i': {
            'available': true,
            'capacity': 5,
            'load': 2,
            'name': 'Demo rider',
            'node': 'N0$i',
          },
      },
      'orders': <String, dynamic>{
        'S001': {
          'state': 'OUT_FOR_DELIVERY',
          'rider': 'R01',
          'window': [720, 840],
          'node': 'N01',
        },
      },
      'report': {'open': 0},
    }),
  );
}

void main() {
  for (final width in [360.0, 390.0]) {
    for (final actor in ['SUP', 'R01', 'C01']) {
      testWidgets('$actor home and queue at $width', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [session.overrideWith(() => DemoSession(actor))],
            child: const MaterialApp(home: Desk()),
          ),
        );
        if (actor == 'SUP') {
          await tester.scrollUntilVisible(
            find.text('Simulation controls'),
            140,
            scrollable: find.byType(Scrollable).first,
          );
        }
        expect(
          find.text('Simulation controls'),
          actor == 'SUP' ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Report rider unavailable'),
          actor == 'R01' ? findsOneWidget : findsNothing,
        );
        await tester.tap(find.text('Cases'));
        await tester.pumpAndSettle();
        expect(find.text('No open exceptions'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
