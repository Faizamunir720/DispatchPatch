part of '../main.dart';

extension _Operations on _Desk {
  List<Widget> overview() {
    final orders = snap.orders;
    int count(String code) =>
        orders.values.where((o) => o['state'] == code).length;
    final delivered = count('DELIVERED'),
        transit = count('OUT_FOR_DELIVERY'),
        ready = count('READY'),
        returned = count('RETURNED');
    final other = orders.length - delivered - transit - ready - returned;
    final active = queue.where((v) => !v.terminal).toList();
    final online = snap.fleet.values.where((f) => f['available']).length;
    return [
      panel([
        tag('PARCELS THIS SHIFT', mint),
        gap,
        ring(
          [
            ('Delivered', delivered, mint),
            ('On route', transit, const Color(0xff7caef8)),
            ('At hub', ready, Colors.white70),
            if (other > 0) ('On hold', other, const Color(0xffffc569)),
            if (returned > 0) ('Returned', returned, const Color(0xffd7b8ff)),
          ],
          '${orders.length}',
          'parcels',
        ),
      ], color: navy),
      if (active.isEmpty)
        tile(
          Icons.task_alt,
          'No open exceptions',
          'See shift outcomes',
          () => setReport(),
          green,
        )
      else ...[
        title('Open cases · ${active.length}'),
        for (final v in active.take(3)) caseLink(v),
        if (active.length > 3)
          TextButton(onPressed: openQueue, child: const Text('View all cases')),
      ],
      if (queue.any((v) => v.escalated))
        tile(
          Icons.warning_amber,
          'Escalated cases',
          'Review issues that could not be resolved',
          openQueue,
          red,
        ),
      tile(
        Icons.tune,
        'Simulation controls',
        'Start an incident or change the time',
        () => go('Simulation', 'B01'),
      ),
      title('Riders · $online of ${snap.fleet.length} available'),
      panel([
        note('Units carried or reserved'),
        for (final e in snap.fleet.entries)
          InkWell(
            onTap: () => go('Fleet', e.key),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: measure(
                "${e.value['name']}  ·  ${e.value['available'] ? e.value['node'] : 'Offline'}",
                "${e.value['load']} / ${e.value['capacity']}",
                e.value['load'] / e.value['capacity'],
                e.value['available'] ? teal : red,
              ),
            ),
          ),
      ]),
    ];
  }

  List<Widget> fleet() {
    final f = snap.fleet[id];
    return [
      panel([
        heading(f['name']),
        note('$id  ·  ${f['node']}'),
        measure(
          'Load',
          '${f['load']} / ${f['capacity']}',
          f['load'] / f['capacity'],
          teal,
        ),
      ]),
      title('Assigned parcels'),
      for (final e in snap.orders.entries)
        if (e.value['rider'] == id) orderTile(e.key, e.value),
    ];
  }

  List<Widget> simulation() => [
    panel([
      heading('Simulation clock'),
      gap,
      note(
        'Moving ahead can expire open requests. A jump of 30 minutes signs you out.',
      ),
      gap,
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final n in {5, 15, 30, 840 - snap.now, 910 - snap.now})
            if (n > 0 && snap.now + n <= 1200)
              OutlinedButton(
                onPressed: () =>
                    controller.send('advance', 'B01', {'minutes': n}),
                child: Text('To ${clock(snap.now + n)}'),
              ),
        ],
      ),
    ]),
    title('Rider incidents'),
    for (final e in snap.fleet.entries)
      if (e.value['available'])
        fold('${e.value['name']} · ${e.key}', [
          for (final k in ['RIDER_UNAVAILABLE', 'HANDOVER_REQUIRED'])
            button(
              eventName(k),
              () => controller.send('incident', e.key, {'reason': k}),
              k == 'RIDER_UNAVAILABLE' ? red : teal,
            ),
        ], icon: Icons.two_wheeler),
    fold('Parcel incidents', [
      for (final e in snap.orders.entries)
        if (e.value['state'] == 'OUT_FOR_DELIVERY') orderTile(e.key, e.value),
    ], icon: Icons.inventory_2_outlined),
  ];
  List<Widget> inbox() {
    final Json messages = snap.data['inbox'];
    return [
      if (messages.isEmpty) title('No notifications'),
      for (final e in messages.entries.toList().reversed)
        Builder(
          builder: (_) {
            final c = snap.cases[e.value['case']];
            final purpose = e.value['purpose'];
            final current =
                c != null &&
                c['wait'] == purpose &&
                e.key == '${c['id']}.${c['version']}.$purpose';
            return tile(
              e.value['read']
                  ? Icons.drafts_outlined
                  : Icons.mark_email_unread_outlined,
              const {
                    'approval': 'Review a plan',
                    'rider': 'Assignment request',
                    'handover': 'Hub exchange',
                    'customer': 'Choose a delivery time',
                  }[purpose] ??
                  'Update',
              current ? CaseView(snap, c).parcels : 'Request closed',
              () {
                controller.send('read', e.key);
                if (c != null) {
                  go('Recovery', e.value['case']);
                }
              },
              current ? teal : muted,
            );
          },
        ),
    ];
  }

  List<Widget> report() {
    final m = snap.data['report'];
    final int resolved = m['resolved'],
        open = m['open'],
        escalated = m['escalated'],
        delivered = m['delivered'],
        timely = m['onTime'],
        feasible = m['feasible'];
    final verified = queue.where((v) => v.resolved);
    final returns = verified.where((v) => v.kind == 'return').length;
    final recovered = verified
        .where((v) => v.kind != 'return')
        .fold<int>(0, (n, v) => n + v.ids.length);
    return [
      panel([
        tag('RECOVERY OUTCOMES', mint),
        gap,
        ring(
          [
            ('Verified', resolved, mint),
            ('In progress', open, const Color(0xffffc569)),
            ('Escalated', escalated, const Color(0xffff9696)),
          ],
          '${open + resolved + escalated}',
          'cases',
        ),
      ], color: navy),
      panel([
        heading('What changed', size: 18),
        gap,
        tag('$recovered parcels delivered after an issue', green),
        note('$returns verified returns to the hub'),
        measure(
          'Cases resolved',
          ratio(resolved, feasible),
          feasible == 0 ? 0 : resolved / feasible,
          teal,
        ),
        note('Includes verified returns. Based on cases with a feasible plan.'),
        measure(
          'Delivered on time',
          ratio(timely, delivered),
          delivered == 0 ? 0 : timely / delivered,
          navy,
        ),
        note('Based on all delivered parcels.'),
      ]),
      if (queue.isNotEmpty) ...[
        title('Results by case'),
        for (final v in queue) caseLink(v),
      ],
      fold('Shift activity', audit()),
    ];
  }

  List<Widget> audit([String? key]) {
    final entries = (snap.data['audit'] as List? ?? []).where(
      (a) => key == null || a['case'] == key,
    );
    return [
      for (final a in entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              tag(clock(a['minute']), muted),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      activity(a),
                      style: const TextStyle(
                        color: navy,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                      ),
                    ),
                    note(
                      '${const {"SUP": "Supervisor", "AGENT": "Recovery assistant"}[a["actor"]] ?? a["actor"]}  ·  #${a["seq"]}',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
