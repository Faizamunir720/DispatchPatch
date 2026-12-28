part of '../main.dart';

extension _Shipments on _Desk {
  Widget orderTile(String s, Json o) => tile(
    Icons.inventory_2_outlined,
    "$s  ·  ${o['name'] ?? o['node']}",
    "${label(o['state'])}\n${clock(o['window'][0])} – ${clock(o['window'][1])}",
    () => go('Shipment', s),
    o['state'] == 'DELIVERED' ? green : navy,
  );
  List<Widget> orders() => [
    if (!snap.supervisor && queue.isNotEmpty) ...[
      title('Needs your response'),
      for (final v in queue) caseLink(v),
    ],
    if (snap.supervisor) button('New shipment', () => go('Create', 'S016')),
    if (snap.rider) ...[
      tag(
        "${snap.fleet[snap.actor]['name']}   ·   ${snap.fleet[snap.actor]['node']}",
      ),
      if (snap.fleet[snap.actor]['available'])
        button(
          'Report rider unavailable',
          () => controller.send('incident', snap.actor, {
            'reason': 'RIDER_UNAVAILABLE',
          }),
          red,
        ),
      button(
        'Simulate arrival at HUB',
        () => controller.send('arrive', snap.actor),
      ),
    ],
    title(snap.rider ? 'My deliveries' : 'Shipments'),
    if (snap.orders.isEmpty) const Text('No parcels assigned'),
    for (final e in snap.orders.entries) orderTile(e.key, e.value),
  ];
  List<Widget> shipment() {
    final o = snap.orders[id];
    if (o == null) return [title('Shipment not found')];
    final ready = o['state'] == 'OUT_FOR_DELIVERY';
    return [
      panel([
        badge(readable(o['state']), o['state'] == 'DELIVERED' ? green : teal),
        gap,
        heading("$id  ·  ${o['name']}"),
        note("${o['area']}  ·  ${o['node']}"),
        gap,
        journey(
          Icons.warehouse_outlined,
          'Hub',
          Icons.location_on_outlined,
          o['node'],
        ),
        gap,
        tag('Delivery window', navy),
        note(windowText(o['window'])),
        gap,
        tag("Rider · ${snap.fleet[o['rider']]?['name'] ?? o['rider']}", navy),
        note(
          o['holder'] == 'NONE'
              ? 'No parcel in transit'
              : "Held by ${o['holder']}",
        ),
        if (o['cod'] > 0) ...[
          gap,
          tag("Cash on delivery · PKR ${o['cod']}", navy),
          note(readable(o['payment'])),
        ],
        if (o['proof'] != '')
          tag("Receipt ${o['proof']} · ${clock(o['time'])}", green),
      ]),
      for (final v in queue)
        if (v.ids.contains(id)) caseLink(v),
      if (snap.rider &&
          o['state'] == 'RETURN_PENDING' &&
          snap.fleet[snap.actor]['node'] != 'HUB')
        button(
          'Simulate arrival at hub',
          () => controller.send('arrive', snap.actor),
        ),
      if (snap.rider && o['state'] == 'READY')
        button('Collect at HUB', () => controller.send('collect', id)),
      if (snap.rider &&
          o['state'] == 'RETURN_PENDING' &&
          snap.fleet[snap.actor]['node'] == 'HUB')
        button(
          'Confirm return at HUB',
          () => controller.send('return', id, {'proof': 'RET-$id'}),
        ),
      if (snap.rider && ready)
        button(
          o['cod'] == 0
              ? 'Submit proof P-$id'
              : 'Confirm simulated COD + proof P-$id',
          () => controller.send('deliver', id, {
            'proof': 'P-$id',
            'collected': o['cod'] > 0,
          }),
        ),
      if (ready)
        fold(
          snap.supervisor || snap.rider
              ? 'Report a problem'
              : 'Request a different time',
          [
            for (final reason in [
              'RESCHEDULE',
              if (snap.rider || snap.supervisor) ...[
                'CUSTOMER_UNAVAILABLE',
                'INCORRECT_ADDRESS',
                'COD_UNPAID',
                'REFUSED',
                'FAILED_ATTEMPT',
              ],
            ])
              button(
                eventName(reason),
                () => controller.send('incident', id, {'reason': reason}),
                navy,
              ),
          ],
          icon: Icons.flag_outlined,
        ),
    ];
  }
}

class CreateForm extends ConsumerStatefulWidget {
  const CreateForm({super.key});
  @override
  ConsumerState<CreateForm> createState() => _Create();
}

class _Create extends ConsumerState<CreateForm> {
  final fields = {
    'Shipment': 'S016',
    'Customer': 'C16',
    'Node': 'N16',
    'Rider': 'R01',
    'Units': '1',
    'COD PKR': '900',
    'Start (HH:mm)': '14:00',
    'End (HH:mm)': '17:00',
  };
  int time(String v) {
    final parts = v.split(':');
    if (!RegExp(r'^\d\d:[0-5]\d$').hasMatch(v)) return -1;
    return int.parse(parts.first) * 60 + int.parse(parts.last);
  }

  @override
  Widget build(BuildContext context) => panel([
    for (final e in fields.entries)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          initialValue: e.value,
          decoration: InputDecoration(labelText: e.key),
          onChanged: (s) => fields[e.key] = s,
        ),
      ),
    button('Create shipment', () async {
      final v = fields.values.toList();
      await ref.read(session.notifier).send('create', v[0], {
        'customer': v[1],
        'node': v[2],
        'rider': v[3],
        'units': int.tryParse(v[4]) ?? -1,
        'cod': int.tryParse(v[5]) ?? -1,
        'start': time(v[6]),
        'end': time(v[7]),
      });
      if (context.mounted && ref.read(session).error.isEmpty) context.pop();
    }),
  ]);
}
