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
  testWidgets('Compare route margins and inspect Gemini activity at 360px', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      ProviderScope(
        overrides: [session.overrideWith(TransferSession.new)],
        child: const MaterialApp(
          home: Desk(page: 'Recovery', id: 'E102'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Gemini · Recommendation'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Margin'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Margin'));
    await t.pumpAndSettle();
    await t.tap(find.text('Margin'));
    await t.pumpAndSettle();
    expect(find.text('20 min'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Decision timeline'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Recommended Hamza'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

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

class TransferSession extends PlanSession {
  @override
  Ui build() {
    final ui = super.build();
    final s = ui.snap!;
    s.fleet['R03'] = {'name': 'Hamza'};
    s.fleet['R04'] = {'name': 'Ali'};
    final a = <String, dynamic>{
      'kind': 'transfer',
      'rider': 'R03',
      'route': <String, dynamic>{'S004': 840},
      'recovered': 840,
      'drive': 55,
      'buffer': 20,
      'spare': 1,
      'capacity': 8,
      'units': 7,
      'objective': 'priority',
      'minutes': 40,
    };
    final b = <String, dynamic>{
      ...a,
      'rider': 'R04',
      'buffer': 15,
      'drive': 45,
    };
    s.cases['E102'].addAll({
      'event': 'RIDER_UNAVAILABLE',
      'sender': 'R01',
      'timeline': [
        {
          'action': 'replan',
          'source': 'System',
          'ok': true,
          'code': 'REJECTED DECLINED',
          'version': 1,
          'rider': 'R04',
        },
        {
          'action': 'recommend_a',
          'source': 'Gemini',
          'ok': true,
          'minute': 720,
          'rider': 'R03',
        },
      ],
      'plan': <String, dynamic>{
        ...a,
        'selection': 'recommend_a',
        'options': {'recommend_a': a, 'recommend_b': b},
        'explanation': 'Preserve a larger deadline margin.',
        'source': 'Gemini',
        'version': 2,
        'until': 735,
      },
    });
    return ui;
  }
}
