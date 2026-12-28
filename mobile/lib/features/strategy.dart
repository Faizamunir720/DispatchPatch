part of '../main.dart';

String objective(Json p) => switch (p['objective']) {
  'priority' => 'Affected parcels first',
  'early finish' => 'Earlier finish',
  _ => 'Shorter drive',
};

class _Comparison extends StatefulWidget {
  final CaseView view;
  const _Comparison(this.view);
  @override
  State<_Comparison> createState() => _ComparisonState();
}

class _ComparisonState extends State<_Comparison> {
  String metric = 'drive';
  @override
  Widget build(BuildContext context) {
    final v = widget.view, p = v.plan!;
    final options = (p['options'] as Map).entries.toList();
    final chosen = p['selection'];
    options.sort(
      (a, b) => a.key == b.key
          ? 0
          : a.key == chosen
          ? -1
          : b.key == chosen
          ? 1
          : (a.value['drive'] as int).compareTo(b.value['drive']),
    );
    final ceiling = options.fold<int>(
      1,
      (n, e) => max<int>(n, e.value[metric]),
    );
    final rows = <Widget>[];
    for (final entry in options) {
      final Json o = entry.value;
      final selected = entry.key == chosen;
      final int n = o[metric];
      final color = selected ? teal : muted;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (selected)
                    const Padding(
                      padding: EdgeInsets.only(right: 5),
                      child: Icon(Icons.stars_rounded, color: teal, size: 19),
                    ),
                  Expanded(
                    child: heading(v.name(o['rider']), size: 16, color: color),
                  ),
                  tag(metric == 'spare' ? '$n free' : '$n min', color),
                ],
              ),
              const SizedBox(height: 6),
              TweenAnimationBuilder<double>(
                tween: Tween(end: n / ceiling),
                duration: const Duration(milliseconds: 320),
                builder: (_, x, _) => LinearProgressIndicator(
                  value: x,
                  backgroundColor: line,
                  color: color,
                  minHeight: 9,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 6),
              note(
                '${objective(o)} · Last affected stop ${clock(o["recovered"])}',
              ),
              if (selected)
                tag('Selected · ${o["units"]}/${o["capacity"]} units', teal),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        gap,
        heading(
          '${rows.length} feasible ${rows.length == 1 ? "route" : "routes"}',
          size: 18,
        ),
        Wrap(
          spacing: 5,
          children: [
            for (final item in const {
              'drive': 'Drive',
              'buffer': 'Margin',
              'spare': 'Space',
            }.entries)
              ChoiceChip(
                showCheckmark: false,
                label: Text(item.value),
                selected: metric == item.key,
                onSelected: (_) => setState(() => metric = item.key),
              ),
          ],
        ),
        note(switch (metric) {
          'drive' => 'Driving time including pickup. Shorter is better.',
          'buffer' => 'Time to spare at the tightest deadline. More is safer.',
          _ =>
            'Unused capacity after assignment. More leaves room for changes.',
        }),
        ...rows.take(2),
        if (rows.length > 2)
          fold(
            'Compare ${rows.length - 2} more',
            rows.skip(2).toList(),
            icon: Icons.bar_chart,
          ),
      ],
    );
  }
}

Widget decisionLog(CaseView v) {
  final events = (v.c['timeline'] as List).cast<Json>();
  final steps = <(String, String, bool)>[];
  for (final e in events) {
    final String k = e['action'];
    final rider = e['rider'] == null ? '' : v.name(e['rider']);
    final title = switch (k) {
      'inspect_resources' => 'Checked available riders',
      'inspect_custody' => 'Located the affected parcels',
      'read_company_policies' => 'Checked branch rules',
      'solve_remaining_routes' => 'Compared routes for travel time',
      'solve_early_finish' => 'Compared shift finish times',
      'solve_priority' => 'Prioritized affected stops',
      'plan_return' => 'Checked return to hub',
      'replan' => 'Reopened plan ${e["version"]}',
      'check_candidate_feasibility' => 'Validated the proposed action',
      'request_supervisor_approval' =>
        'Requested approval · Plan ${e["version"]}',
      'verify_resolution' =>
        e['code'] == 'RESOLVED'
            ? 'Verified all receipts'
            : 'Checking delivery proof',
      'commit_assignment' => 'Updated the manifest',
      'escalate_exception' => 'Sent for manual review',
      _ => k.startsWith('recommend_') ? 'Recommended $rider' : readable(k),
    };
    steps.add((
      e['ok'] == true ? title : 'Action paused',
      [
        e['source'].toString(),
        if (e['minute'] != null) clock(e['minute']),
        if ((e['retries'] ?? 0) > 0) 'Retries ${e["retries"]}',
        if (e['count'] != null) '${e["count"]} feasible',
        if (k == 'replan') '$rider · ${reasonText(e["code"])}',
        if (e['ok'] != true) reasonText(e['code']),
      ].join(' · '),
      e['ok'] == true,
    ));
  }
  if (!v.terminal && !v.blocked && v.wait.isEmpty) {
    steps.add(('Investigating', 'Waiting for the next result', false));
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading('Decision timeline', size: 18),
      gap,
      trail(
        steps.reversed.take(4).toList().reversed.toList(),
        stopped: v.blocked,
      ),
      if (steps.length > 4)
        fold('Earlier actions', [trail(steps.take(steps.length - 4).toList())]),
    ],
  );
}
