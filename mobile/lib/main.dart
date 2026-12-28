import 'dart:math';
import 'package:flutter/material.dart';
import 'domain/recovery.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'application/session.dart';
import 'domain/models.dart';
part 'features/visuals.dart';
part 'features/route.dart';
part 'features/strategy.dart';
part 'features/login.dart';
part 'features/operations.dart';
part 'features/recovery.dart';
part 'features/shipments.dart';

const navy = Color(0xff102640),
    teal = Color(0xff006e69),
    amber = Color(0xff965100),
    red = Color(0xffaf303d),
    green = Color(0xff176e41);
void main() => runApp(const ProviderScope(child: Dispatch()));
final router = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => const Desk(),
      routes: [
        GoRoute(
          path: ':page/:id',
          builder: (_, s) => Desk(
            page: s.pathParameters['page']!,
            id: s.pathParameters['id']!,
          ),
        ),
      ],
    ),
  ],
);

class Dispatch extends StatelessWidget {
  const Dispatch({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp.router(
    routerConfig: router,
    debugShowCheckedModeBanner: false,
    title: 'DispatchPatch',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: teal,
        primary: teal,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xfff3f6f8),
      dividerColor: line,
      navigationBarTheme: const NavigationBarThemeData(
        height: 68,
        backgroundColor: Colors.white,
        indicatorColor: Color(0xffcef4e9),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: navy),
        ),
      ),
      cardTheme: const CardThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),

      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: navy,
        surfaceTintColor: Colors.white,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: "Roboto",
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: navy,
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
  );
}

Widget title(String text) => Padding(
  padding: const EdgeInsets.only(top: 16, bottom: 10),
  child: Text(
    text,
    style: const TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w800,
      color: navy,
    ),
  ),
);
Widget panel(List<Widget> children, {Color color = Colors.white}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: const Color(0x100f2640)),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);
Widget tag(String s, [Color color = teal]) => Text(
  s,
  style: TextStyle(color: color, fontWeight: FontWeight.w700, height: 1.6),
);
Widget button(String s, VoidCallback tap, [Color color = teal]) => Padding(
  padding: const EdgeInsets.only(top: 8),
  child: FilledButton(
    onPressed: tap,
    style: FilledButton.styleFrom(backgroundColor: color),
    child: Text(s, textAlign: TextAlign.center),
  ),
);
Widget tile(
  IconData icon,
  String name,
  String detail,
  VoidCallback tap, [
  Color tone = teal,
]) => Card(
  elevation: 0,
  color: Colors.white,
  margin: const EdgeInsets.only(bottom: 8),
  child: ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    leading: CircleAvatar(
      backgroundColor: tone.withValues(alpha: 0.09),
      foregroundColor: tone,
      child: Icon(icon),
    ),
    title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
    subtitle: Text(detail),
    trailing: const Icon(Icons.chevron_right),
    onTap: tap,
  ),
);

class Desk extends ConsumerStatefulWidget {
  final String page, id;
  const Desk({super.key, this.page = '', this.id = ''});
  @override
  ConsumerState<Desk> createState() => _Desk();
}

class _Desk extends ConsumerState<Desk> {
  int tab = 0;
  String filter = 'All';
  void setReport() => setState(() => tab = 4);
  void openQueue() => setState(() {
    tab = snap.supervisor ? 2 : 1;
    filter = "All";
  });
  void changeFilter(String value) => setState(() => filter = value);
  String get id => widget.id;
  Session get controller => ref.read(session.notifier);
  Snapshot get snap => ref.read(session).snap!;
  void go(String page, String key) => context.push('/$page/$key');
  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(session);
    if (ui.snap == null) {
      tab = 0;
      return Login(ui);
    }
    final s = ui.snap!;
    final nav = [
      if (s.supervisor) ('Overview', Icons.grid_view_rounded),
      ('Parcels', Icons.inventory_2_outlined),
      ('Cases', Icons.route_outlined),
      ('Inbox', Icons.notifications_none),
      if (s.supervisor) ('Report', Icons.bar_chart),
    ];
    if (tab >= nav.length) tab = 0;
    final page = widget.page.isEmpty ? nav[tab].$1 : widget.page;
    final items = switch (page) {
      'Overview' => overview(),
      'Parcels' => orders(),
      'Shipment' => shipment(),
      'Cases' => cases(),
      'Recovery' => recovery(),
      'Report' => report(),
      'Simulation' => simulation(),
      'Fleet' => fleet(),
      'Create' => [const CreateForm()],
      _ => inbox(),
    };
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(page, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              '${s.supervisor ? "Supervisor" : s.actor}  ·  ${clock(s.now)} PKT',
              style: const TextStyle(
                color: muted,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        toolbarHeight: 72,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: controller.refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () async {
              await controller.logout();
              if (context.mounted) context.go('/');
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if ((s.data['agent'] ?? '').toString().startsWith('TEST'))
              tag('Test simulation · AI disabled', amber),
            if (ui.busy) const LinearProgressIndicator(),
            if (ui.error.isNotEmpty)
              ListTile(
                tileColor: const Color(0xffffeee2),
                title: Text(
                  ui.offline
                      ? 'Offline · last sync ${clock(s.now)} PKT'
                      : ui.error,
                ),
                trailing: TextButton(
                  onPressed: controller.refresh,
                  child: const Text('Retry'),
                ),
              ),
            Expanded(
              child: AbsorbPointer(
                absorbing: ui.busy || ui.offline,
                child: RefreshIndicator(
                  onRefresh: controller.refresh,
                  child: ListView(
                    key: PageStorageKey(page + id),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: items,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: widget.page.isEmpty
          ? NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: [
                for (final n in nav)
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible:
                          n.$1 == 'Cases' && queue.any((v) => v.action),
                      backgroundColor: red,
                      child: Icon(n.$2),
                    ),
                    label: n.$1,
                  ),
              ],
            )
          : null,
    );
  }
}
