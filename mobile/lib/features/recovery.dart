part of '../main.dart';

extension _Recovery on _Desk {
  Color tone(CaseView v) => v.blocked || v.escalated
      ? red
      : v.action
      ? amber
      : v.resolved
      ? green
      : teal;
  Widget caseLink(CaseView v) => tile(
    v.blocked
        ? Icons.cloud_off_outlined
        : v.resolved
        ? Icons.check_circle_outline
        : v.action
        ? Icons.pending_actions_outlined
        : Icons.schedule,
    v.event,
    '${v.parcels}  ·  ${v.status}${v.due == null ? "" : " by ${clock(v.due)}"}',
    () => go('Recovery', v.c['id']),
    tone(v),
  );
  List<CaseView> get queue {
    final cases = snap.cases.values.map((c) => CaseView(snap, c)).toList();
    int priority(CaseView v) => v.action
        ? 0
        : v.terminal
        ? 2
        : 1;
    cases.sort((a, b) => priority(a).compareTo(priority(b)));
    return cases;
  }

  List<Widget> cases() {
    final options = {
      'All': 'All cases',
      'OPEN': 'New',
      'INVESTIGATING': 'Investigating',
      'AWAITING_APPROVAL': 'For approval',
      'EXECUTING': 'In progress',
      'VERIFYING': 'Checking proof',
      'RESOLVED': 'Verified',
      'ESCALATED': 'Needs review',
    };
    final list = queue
        .where((v) => filter == 'All' || v.state == filter)
        .toList();
    return [
      if (snap.supervisor)
        Wrap(
          spacing: 8,
          children: [
            for (final e in options.entries)
              if (e.key == 'All' ||
                  filter == e.key ||
                  queue.any((v) => v.state == e.key))
                ChoiceChip(
                  label: Text(e.value),
                  selected: filter == e.key,
                  onSelected: (_) => changeFilter(e.key),
                ),
          ],
        ),
      if (list.isEmpty)
        panel([
          const Icon(Icons.task_alt, size: 36, color: teal),
          gap,
          Center(
            child: heading(
              filter == 'All' ? 'No open exceptions' : 'No matching cases',
              size: 18,
            ),
          ),
        ]),
      for (final group in [
        'Your next actions',
        'In progress',
        'Closed cases',
      ]) ...[
        if (list.any(
          (v) =>
              (v.action
                  ? 'Your next actions'
                  : v.terminal
                  ? 'Closed cases'
                  : 'In progress') ==
              group,
        ))
          title(group),
        for (final v in list)
          if ((v.action
                  ? 'Your next actions'
                  : v.terminal
                  ? 'Closed cases'
                  : 'In progress') ==
              group)
            caseLink(v),
      ],
    ];
  }

  Widget diagram(CaseView v) {
    final p = v.plan!;
    if (v.kind == 'return') {
      return journey(
        Icons.two_wheeler,
        v.person,
        Icons.warehouse_outlined,
        'Branch hub',
      );
    }
    if (v.kind == 'retry') {
      final o = snap.orders[v.ids.first];
      return journey(
        Icons.schedule,
        p['commit'] == null ? windowText(o?['window']) : 'Original slot',
        Icons.event_available,
        windowText(p['window']),
      );
    }
    return journey(
      Icons.two_wheeler,
      v.name(v.c['sender']),
      Icons.two_wheeler,
      v.person,
      viaHub: true,
    );
  }

  Widget progress(CaseView v) {
    final p = v.plan;
    final acks = p?['acks'] ?? {};
    final isReturn = v.kind == 'return';
    final steps = <(String, String, bool)>[
      ('Issue reported', v.event, true),
      (
        'Plan prepared',
        p == null
            ? 'Reviewing the available options'
            : 'Plan ${p['version']} · ${v.person}',
        p != null,
      ),
      (
        'Supervisor approval',
        p?['approved'] == null ? '' : 'Approved at ${clock(p!['approved'])}',
        p?['approved'] != null,
      ),
      ('Rider acceptance', p == null ? '' : v.person, p?['accepted'] != null),
      if (v.kind == 'transfer')
        (
          'Exchange at the hub',
          '${acks.length} of 2 riders confirmed',
          p?['receipt'] != null,
        ),
      if (p != null)
        (
          isReturn ? 'Hub receipt' : 'Delivery proof',
          '${v.done} of ${v.ids.length} recorded',
          v.done == v.ids.length,
        ),
      ('Verified outcome', v.resolved ? 'Complete' : '', v.resolved),
    ];
    return panel([
      heading('Recovery progress', size: 17),
      gap,
      trail(steps, stopped: v.blocked || v.escalated),
    ]);
  }

  List<Widget> recovery() {
    final c = snap.cases[id];
    if (c == null) {
      return [
        panel([
          const Icon(Icons.task_alt, color: teal, size: 40),
          gap,
          heading('No pending request'),
          gap,
          note(
            'Check Cases for new requests or Parcels for your updated deliveries.',
          ),
        ]),
      ];
    }
    final v = CaseView(snap, c);
    final w = v.wait, p = v.plan;
    final route = p?['route'] as Json?;
    Widget act(
      String name,
      String action, [
      Json more = const {},
      Color color = teal,
    ]) => button(
      name,
      () => controller.send(action, id, {'version': c['version'], ...more}),
      color,
    );
    if (!snap.supervisor) {
      return [
        panel([
          badge(v.status, tone(v)),
          gap,
          heading(v.event),
          gap,
          note('${v.parcels}   ·   Respond by ${clock(v.due)}'),
          if (w == 'customer') ...[
            title('When can you receive it?'),
            note(
              'Choose a two-hour window. Dispatch will check the route before confirming.',
            ),
            for (final h in [13, 15, 17])
              if (h * 60 + 120 > snap.now)
                act('$h:00 – ${h + 2}:00', 'confirm', {
                  'start': h * 60,
                  'end': (h + 2) * 60,
                }),
            act('Refuse delivery', 'refuse', {}, red),
          ] else if (w == 'rider') ...[
            gap,
            heading(switch (v.kind) {
              'return' => 'Bring the parcel back to the hub',
              'retry' => 'Deliver during the new time slot',
              'transfer' => 'Collect ${v.ids.length} parcels at the hub',
              _ => 'Review this rider request',
            }, size: 18),
            gap,
            note(switch (v.kind) {
              'return' =>
                'Accept, then open the parcel and confirm its return at the hub.',
              'retry' => 'New window · ${windowText(c['window'])}',
              'transfer' =>
                'Both riders must confirm the exchange before these parcels move to your list.',
              _ => 'Accept to receive the next instructions.',
            }),
            act('Accept assignment', 'accept'),
            if (v.kind == 'transfer' || v.kind.isEmpty)
              act('Decline · capacity', 'reject', {
                'reason': 'CAPACITY',
              }, amber),
            act('Decline request', 'reject', {'reason': 'DECLINED'}, red),
          ] else if (w == 'handover') ...[
            title('Parcel exchange at the hub'),
            note('Check each label before confirming the entire group.'),
            for (final s in v.ids)
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(s),
              ),
            if (c['signed'] == true)
              tag('Waiting for the other rider')
            else
              act('At the hub · confirm all parcels', 'handover', {
                'node': 'HUB',
                'parcels': v.ids,
              }),
          ],
        ]),
      ];
    }
    final needsApproval = w == 'approval' && !v.terminal;
    final old = c['history'] as List? ?? [];
    return [
      panel([
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            badge(v.status, tone(v)),
            if (v.due != null) tag('Due ${clock(v.due)}', muted),
          ],
        ),
        gap,
        heading(v.terminal || p == null ? v.event : v.decision),
        const SizedBox(height: 6),
        note(
          [
            if (p != null && !v.terminal) v.event,
            if (v.kind != 'return' || v.terminal) v.parcels,
            if (p != null) 'Plan ${p['version']}',
          ].join('  ·  '),
        ),
        if (p != null && !v.terminal) ...[
          gap,
          diagram(v),
          gap,
          if ((p['explanation'] ?? '').isNotEmpty) ...[
            badge('${p["source"]} · Recommendation', teal),
            gap,
            note(p['explanation'], color: navy),
          ] else
            note(v.why, color: navy),
          if (p['drive'] != null) ...[
            gap,
            tag(
              'Last affected stop ${clock(p["recovered"])} · ${p["buffer"]} min margin',
              navy,
            ),
          ],
          if (v.kind == 'transfer')
            measure(
              'Load after handover',
              "${p['units']} / ${p['capacity']}",
              p['units'] / p['capacity'],
              teal,
            ),
        ],
        if (old.isNotEmpty && !v.terminal) ...[
          gap,
          if (p != null)
            heading('${v.name(old.last["rider"])} → ${v.person}', size: 16),
          if (p?['drive'] != null && old.last['drive'] != null)
            note(
              'Drive ${old.last["drive"]} → ${p!["drive"]} min · Margin ${old.last["buffer"]} → ${p["buffer"]} min',
            ),
          note(
            'Previous plan · ${reasonText(old.last['outcome'])}',
            color: amber,
          ),
        ],
        gap,
        const Divider(height: 1, color: line),
        gap,
        tag(
          v.terminal
              ? 'Outcome'
              : needsApproval
              ? 'After you approve'
              : 'Next step',
          navy,
        ),
        note(v.blocked ? c['blocked'] : v.next),
        if (w == 'proof') ...[
          gap,
          for (final sid in v.ids)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                (snap.orders[sid]?['proof'] ?? '') == ''
                    ? Icons.schedule
                    : Icons.task_alt,
                color: teal,
              ),
              title: Text(sid),
              subtitle: Text(
                (snap.orders[sid]?['proof'] ?? '') == ''
                    ? 'Waiting for receipt'
                    : 'Verified by rider · ${snap.orders[sid]['proof']}',
              ),
            ),
        ],
        if (v.blocked) act('Retry investigation', 'resume'),
        if (p?['drive'] != null && p?['options'] != null && !v.terminal)
          _Comparison(v),
        if (needsApproval) ...[
          gap,
          act(switch (v.kind) {
            'return' => 'Approve return to hub',
            'retry' => 'Approve new time',
            _ => 'Approve handover',
          }, 'approve'),
          TextButton(
            onPressed: () =>
                controller.send('deny', id, {'version': c['version']}),
            child: const Text('Reject this plan', style: TextStyle(color: red)),
          ),
        ],
      ]),
      if (c['timeline'] != null) panel([decisionLog(v)]),
      if (route != null && route.isNotEmpty)
        fold('Route · ${p!['minutes']} min travel', [
          note('Estimated arrivals for ${v.person}'),
          gap,
          _RoutePlot(v, route),
          for (final e in route.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Text(clock(e.value)),
              title: Text(
                '${route.keys.toList().indexOf(e.key) + 1}. ${e.key}',
                style: TextStyle(
                  color: v.ids.contains(e.key) ? teal : navy,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(snap.orders[e.key]?['area'] ?? ''),
              trailing: Icon(
                v.ids.contains(e.key)
                    ? Icons.my_location
                    : Icons.place_outlined,
                color: v.ids.contains(e.key) ? teal : muted,
              ),
            ),
        ], icon: Icons.route_outlined),
      progress(v),
      if (old.isNotEmpty)
        fold('Earlier plans', [
          for (final prior in old) ...[
            tag("Plan ${prior['version']} · ${v.name(prior['rider'])}"),
            note(reasonText(prior['outcome'])),
            gap,
          ],
        ]),
      fold('Parcel details', [
        for (final key in v.ids)
          if (snap.orders[key] != null) orderTile(key, snap.orders[key]),
      ], icon: Icons.inventory_2_outlined),
      fold('Activity history', [
        ...audit(id),
        gap,
        note('Case $id · ${snap.data['agent']}'),
      ]),
    ];
  }
}
