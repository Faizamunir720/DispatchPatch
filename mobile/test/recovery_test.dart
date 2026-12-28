import 'package:dispatchpatch/application/session.dart';
import 'package:dispatchpatch/domain/models.dart';
import 'package:dispatchpatch/domain/recovery.dart';
import 'package:dispatchpatch/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class PlanSession extends Session {
  String? submitted;
  @override
  Ui build() => Ui(
    Snapshot({
      'actor': 'SUP',
      'now': 720,
      'agent': 'Ollama',
      'audit': [
        {
          'case': 'E102',
          'minute': 720,
          'action': 'read_company_policies',
          'actor': 'AGENT',
          'seq': 2,
          'result': '{"data":{"service":[600,1140]}}',
        },
      ],
      'fleet': <String, dynamic>{
        'R01': {'name': 'Adeel Noor'},
      },
      'orders': <String, dynamic>{
        'S004': {
          'name': 'Saad M.',
          'node': 'N04',
          'window': [720, 1080],
          'state': 'FAILED_ATTEMPT',
          'proof': '',
        },
      },
      'cases': <String, dynamic>{
        'E102': {
          'id': 'E102',
          'ids': ['S004'],
          'event': 'INCORRECT_ADDRESS',
          'state': 'AWAITING_APPROVAL',
          'wait': 'approval',
          'expires': 735,
          'version': 1,
          'plan': {
            'kind': 'return',
            'rider': 'R01',
            'route': <String, dynamic>{},
            'version': 1,
            'until': 735,
          },
        },
      },
    }),
  );
  @override
  Future<void> send(
    String action,
    String target, [
    Json fields = const {},
  ]) async {
    submitted = '$action-$target-${fields["version"]}';
  }
}

void main() {
  test('Audit descriptions omit raw JSON and preserve failure meaning', () {
    expect(
      activity({'action': 'inspect_resources', 'result': '{"ok":true}'}),
      'Checked rider capacity and availability',
    );
    expect(
      activity({'action': 'approve', 'result': '"FORBIDDEN"'}),
      contains('declined'),
    );
  });
  testWidgets('S004 explains the return and approves the displayed version', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mock = PlanSession();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [session.overrideWith(() => mock)],
        child: const MaterialApp(
          home: Desk(page: 'Recovery', id: 'E102'),
        ),
      ),
    );
    expect(find.text('Return S004 to the hub'), findsOneWidget);
    expect(find.textContaining('U-R01'), findsOneWidget);
    expect(find.textContaining('{"data"'), findsNothing);
    final approve = find.text('Approve return to hub');
    await tester.ensureVisible(approve);
    await tester.pumpAndSettle();
    await tester.tap(approve);
    await tester.pump();
    expect(mock.submitted, 'approve-E102-1');
    await tester.scrollUntilVisible(
      find.text('Activity history'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Activity history'));
    await tester.pumpAndSettle();
    expect(find.text('Checked delivery and return rules'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
