import 'package:dispatchpatch/main.dart' as app;
import 'package:dispatchpatch/application/session.dart';
import 'package:dispatchpatch/domain/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Android sessions recover the outage with a rejected first proposal',
    (t) async {
      app.main();
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('U-SUP'));
      await t.tap(find.text('U-SUP'));
      await t.pump();
      await t.ensureVisible(find.text('Sign in'));
      await t.tap(find.text('Sign in'));
      for (int i = 0; i < 40 && find.text('Overview').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('PARCELS THIS SHIFT'), findsOneWidget);
      final container = ProviderScope.containerOf(
        t.element(find.byType(app.Desk)),
        listen: false,
      );
      final s = container.read(session.notifier);
      Snapshot view() => container.read(session).snap!;
      expect(view().data['agent'], contains('TEST ADAPTER'));
      expect(view().cases, isEmpty);
      expect(view().now, 720);
      Future<void> sign(String a) async {
        await s.logout();
        await t.pump();
        await s.login('U-$a', 'Welcome123!');
        await t.pump();
        expect(view().actor, a);
      }

      Future<void> send(
        String action,
        String target, [
        Json fields = const {},
      ]) async {
        await s.send(action, target, fields);
        await t.pump();
        expect(container.read(session).error, isEmpty);
      }

      Future<void> waitFor(String key, String value) async {
        for (int i = 0; i < 30; i++) {
          await s.refresh();
          if (view().cases.isNotEmpty &&
              view().cases.values.first[key] == value) {
            return;
          }
          await t.pump(const Duration(milliseconds: 500));
        }
        fail('Expected $key=$value');
      }

      await send('incident', 'R02', {'reason': 'RIDER_UNAVAILABLE'});
      await waitFor('wait', 'approval');
      final cid = view().cases.keys.first;
      await send('approve', cid, {'version': 1});
      await sign('R03');
      await waitFor('wait', 'rider');
      await send('reject', cid, {'version': 1, 'reason': 'CAPACITY'});
      await sign('SUP');
      await waitFor('wait', 'approval');
      expect(view().cases[cid]['plan']['rider'], 'R04');
      await send('approve', cid, {'version': 2});
      await sign('R04');
      await waitFor('wait', 'rider');
      await send('accept', cid, {'version': 2});
      final parcels = ['S005', 'S006', 'S007'];
      for (final a in ['R04', 'R02']) {
        if (view().actor != a) {
          await sign(a);
        }
        await waitFor('wait', 'handover');
        await send('handover', cid, {
          'version': 2,
          'node': 'HUB',
          'parcels': parcels,
        });
      }
      await sign('SUP');
      await waitFor('state', 'VERIFYING');
      await s.send('advance', 'B01', {'minutes': 120});
      await t.pump();
      await s.login('U-R04', 'Welcome123!');
      for (final id in parcels) {
        await send('deliver', id, {'proof': 'P-$id', 'collected': true});
      }
      await sign('SUP');
      await waitFor('state', 'RESOLVED');
      expect(view().data['report']['resolved'], 1);
    },
    skip: !const bool.fromEnvironment('ISOLATED_TEST_DB'),
  );
}
