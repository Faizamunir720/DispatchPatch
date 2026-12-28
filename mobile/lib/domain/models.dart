typedef Json = Map<String, dynamic>;
String clock(int? n) => n == null
    ? '—'
    : '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
String label(String s) => s.replaceAll('_', ' ').toLowerCase();
String ratio(int n, int d) =>
    d == 0 ? 'N/A' : '${(100 * n / d).round()}%  ·  $n/$d';

class Snapshot {
  final Json data;
  Snapshot(this.data);
  String get actor => data['actor'];
  bool get supervisor => actor == 'SUP';
  bool get rider => actor.startsWith('R');
  Json get orders => data['orders'];
  Json get fleet => data['fleet'];
  Json get cases => data['cases'];
  int get now => data['now'];
}
