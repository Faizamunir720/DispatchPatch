import 'dart:convert';
import 'models.dart';

String readable(String s) {
  final words = label(s);
  return words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
}

String eventName(String s) =>
    const {
      'INCORRECT_ADDRESS': 'Incorrect address',
      'RESCHEDULE': 'Reschedule delivery',
      'CUSTOMER_UNAVAILABLE': 'Customer unavailable',
      'FAILED_ATTEMPT': 'Delivery attempt failed',
      'REFUSED': 'Customer refused the parcel',
      'COD_UNPAID': 'Payment unavailable',
      'HANDOVER_REQUIRED': 'Parcel handover needed',
      'RIDER_UNAVAILABLE': 'Rider unavailable',
    }[s] ??
    readable(s);

String windowText(dynamic w) =>
    w == null ? 'Time pending' : '${clock(w[0])} – ${clock(w[1])}';
String reasonText(String? reason) {
  final s = reason ?? '';
  return const {
        'REJECTED CAPACITY':
            'The rider declined because there was too little space.',
        'REJECTED DECLINED': 'The rider declined the assignment.',
        'DENIED': 'The supervisor declined this plan.',
        'STALE': 'Shipment or fleet details changed. A new review is needed.',
        'EXPIRED': 'The previous decision window expired.',
        'CUSTOMER_TIMEOUT': 'The customer did not respond in time.',
        'VERIFY_FAILED': 'The required receipts were missing at the deadline.',
        'NO_FEASIBLE_ROUTE':
            'No eligible rider could take this load within the delivery windows.',
        'SOLVER_TIMEOUT_OR_UNKNOWN':
            'The route planner could not confirm a safe route in time.',
        'MODEL_TIMEOUT': 'The recovery assistant ran out of time.',
        'VERIFIED': 'All required receipts have been verified.',
      }[s] ??
      readable(s);
}

class CaseView {
  final Snapshot s;
  final Json c;
  CaseView(this.s, this.c);
  Json? get plan => c['plan'];
  List<String> get ids => List<String>.from(c['ids']);
  String get parcels => ids.join(', ');
  String get event => eventName(c['event']);
  String get wait => c['wait'] ?? '';
  String get state => c['state'];
  bool get blocked => (c['blocked'] ?? '') != '';
  bool get resolved => state == 'RESOLVED';
  bool get escalated => state == 'ESCALATED';
  bool get terminal => resolved || escalated;
  bool get action =>
      !terminal &&
      (blocked || (!s.supervisor && c['signed'] != true) || wait == 'approval');
  String get kind => plan?['kind'] ?? c['kind'] ?? '';
  String get rider => plan?['rider'] ?? c['sender'] ?? s.actor;
  String name(String code) => s.fleet[code]?['name'] ?? code;
  String get person => name(rider);
  int get done =>
      ids.where((id) => (s.orders[id]?['proof'] ?? '') != '').length;
  int? get due {
    if (terminal || blocked || wait.isEmpty) return null;
    final int? until = plan?['until'];
    final int? expires = c['expires'];
    if (wait == 'proof' || until == null) return expires;
    return expires == null || until < expires ? until : expires;
  }

  String get status {
    if (resolved) return 'Verified';
    if (escalated) return 'Needs review';
    if (blocked) return 'Assistant paused';
    return switch (wait) {
      'approval' => 'Review needed',
      'customer' => s.supervisor ? 'Customer reply due' : 'Choose a time',
      'rider' => s.supervisor ? 'Waiting for rider' : 'Review assignment',
      'handover' => c['signed'] == true ? 'Confirmation sent' : 'Hub handover',
      'proof' => kind == 'return' ? 'Return pending' : 'Delivery pending',
      'reserved' => 'Checking handover',
      _ =>
        state == 'VERIFYING'
            ? 'Checking receipts'
            : state == 'EXECUTING'
            ? 'Preparing next step'
            : 'Investigating',
    };
  }

  String get decision => switch (kind) {
    'return' => 'Return $parcels to the hub',
    'retry' => 'Reschedule $parcels',
    'transfer' =>
      'Move ${ids.length} ${ids.length == 1 ? "parcel" : "parcels"} to $person',
    _ => event,
  };
  String get why {
    if (kind == 'return') {
      if (c['event'] == 'INCORRECT_ADDRESS') {
        return 'The address can’t be changed in transit. Returning the parcel prevents delivery to the wrong person.';
      }
      if (c['response'] == 'refuse' || c['event'] == 'REFUSED') {
        return 'The customer declined delivery. The rider must bring the parcel back and record a receipt.';
      }
      if (c['event'] == 'COD_UNPAID') {
        return 'Payment could not be collected. Returning the parcel keeps it in company custody.';
      }
      return 'No more delivery attempts are allowed for this parcel.';
    }
    if (kind == 'retry') {
      return 'The customer confirmed this time. The updated route fits the rider’s remaining stops.';
    }
    if (kind == 'transfer') {
      return '${name(c['sender'])} needs to hand over $parcels. The proposed route fits $person’s capacity and delivery deadlines.';
    }
    return '';
  }

  String get next {
    if (blocked) {
      return 'Check the AI service and retry the investigation.';
    }
    if (escalated) return reasonText(c['reason']);
    if (resolved) {
      return kind == 'return'
          ? 'The hub received $parcels. The return receipt was verified.'
          : 'Delivery proof was verified for $parcels.';
    }
    if (wait == 'customer') {
      return '${s.orders[ids.first]?['name'] ?? 'The customer'} (U-${s.orders[ids.first]?['customer']}) must choose a new time in Cases.';
    }
    if (wait == 'rider') {
      return '$person (U-$rider) must accept the ${kind == "return" ? "return" : "assignment"} in Cases.';
    }
    if (wait == 'handover') {
      final remaining = [c['sender'], rider]
          .where((r) => plan?['acks']?[r] == null)
          .map((r) => name(r))
          .join(' and ');
      return '$remaining must confirm the exchange at the hub.';
    }
    if (wait == 'proof') {
      return kind == 'return'
          ? '$person must confirm the return from Parcels at the hub.'
          : '$person must submit delivery proof for ${ids.length - done} remaining.';
    }
    if (wait == 'approval') {
      return switch (kind) {
        'return' =>
          '$person (U-$rider) must accept the request, then confirm the return at the hub.',
        'retry' =>
          '$person (U-$rider) must accept the new time before the next attempt.',
        _ =>
          '$person (U-$rider) must accept. Both riders then confirm the exchange at the hub.',
      };
    }
    return state == 'VERIFYING'
        ? 'Checking the receipts against the approved plan.'
        : state == 'EXECUTING'
        ? 'Preparing the rider instructions.'
        : 'Checking parcel locations, rider capacity and company rules.';
  }
}

String activity(Json a) {
  final raw = a['result'];
  dynamic result;
  try {
    result = raw is String ? jsonDecode(raw) : raw;
  } on FormatException {
    result = null;
  }
  if (result is String && result != 'OK' && result != 'reset') {
    return 'Request declined · ${readable(result)}';
  }
  if (result is Map && result['ok'] == false) {
    return 'Action paused · ${reasonText(result['code'])}';
  }
  final String k = a['action'];
  final data = result is Map ? result['data'] : null;
  if (k == 'incident' && result is Map) {
    return 'Reported ${eventName(result["reason"] ?? "incident").toLowerCase()}';
  }
  if (k == 'verify_resolution') {
    return result is Map && result['code'] == 'RESOLVED'
        ? 'Verified all receipts'
        : 'Checked available receipts';
  }
  if (k.startsWith('solve_') && data is Map) {
    return data['error'] != null
        ? reasonText(data['error'])
        : 'Planned ${data['route']?.length ?? 0} stops for ${data['rider']}';
  }
  return const {
        'read_company_policies': 'Checked delivery and return rules',
        'inspect_resources': 'Checked rider capacity and availability',
        'inspect_custody': 'Confirmed who holds the parcels',
        'request_customer_confirmation': 'Asked the customer for a new time',
        'plan_return': 'Prepared a return to the hub',
        'check_candidate_feasibility': 'Validated the proposed action',
        'request_supervisor_approval': 'Sent the plan for approval',
        'approve': 'Approved the plan',
        'deny': 'Declined the plan',
        'request_rider_acknowledgment': 'Asked the rider to accept',
        'accept': 'Accepted the assignment',
        'reject': 'Declined the assignment',
        'handover': 'Confirmed parcels at the hub',
        'initiate_parcel_handover': 'Requested a hub exchange',
        'confirm_parcel_handover': 'Verified both riders’ receipts',
        'commit_assignment': 'Updated the delivery list',
        'escalate_exception': 'Requested supervisor review',
        'resume': 'Restarted the investigation',
        'confirm': 'Confirmed a new time',
        'refuse': 'Declined delivery',
        'deliver': 'Submitted delivery proof',
        'return': 'Recorded a return receipt',
        'arrive': 'Reached the hub',
        'login': 'Signed in',
        'logout': 'Signed out',
        'read': 'Opened a notification',
        'advance': 'Advanced simulation time',
        'BASE': 'Started a new shift',
      }[k] ??
      readable(k);
}
