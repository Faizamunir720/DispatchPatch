import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dispatchpatch/main.dart';
import 'package:dispatchpatch/domain/models.dart';
import 'package:dispatchpatch/application/session.dart';

class Preview extends Session {
  final Json data;
  Preview(this.data);
  @override
  Ui build() => Ui(Snapshot(data));
}

void main() {
  testWidgets('Preview saved demonstration state', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    final dir = Platform.environment['FONT_DIR']!;
    final data = jsonDecode(
      File(Platform.environment['SAMPLE']!).readAsStringSync(),
    );
    await t.runAsync(() async {
      for (final pair in {
        'Roboto': ['Roboto-Regular.ttf', 'Roboto-Bold.ttf'],
        'MaterialIcons': ['MaterialIcons-Regular.otf'],
      }.entries) {
        final loader = FontLoader(pair.key);
        for (final font in pair.value) {
          loader.addFont(
            Future.value(
              ByteData.sublistView(File('$dir/$font').readAsBytesSync()),
            ),
          );
        }
        await loader.load();
      }
    });
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [session.overrideWith(() => Preview(data))],
          child: const Dispatch(),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> save(String name) async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          '../docs/screens/$name.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await save('overview');
    await t.tap(find.text('Incorrect address'));
    await t.pumpAndSettle();
    await save('return');
    router.pop();
    await t.pumpAndSettle();
    await t.tap(find.text('Report'));
    await t.pumpAndSettle();
    await save('report');
    final evidence = jsonDecode(
      File('../docs/evidence/android-case.json').readAsStringSync(),
    );
    final c = evidence['case'];
    data['cases'][c['id']] = c;
    data['orders'].addAll(evidence['orders']);
    router.push('/Recovery/${c['id']}');
    await t.pumpAndSettle();
    final route = find.textContaining('min travel');
    await t.ensureVisible(route);
    await t.tap(route);
    await t.pumpAndSettle();
    await t.ensureVisible(route);
    await t.pumpAndSettle();
    await save('route');
  });
}
