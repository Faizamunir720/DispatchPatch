part of '../main.dart';

const muted = Color(0xff52667a),
    mint = Color(0xff52e0bf),
    line = Color(0xffe2e9ee);
const gap = SizedBox(height: 12);
Widget heading(String s, {Color color = navy, double size = 22}) => Text(
  s,
  style: TextStyle(
    color: color,
    fontWeight: FontWeight.w800,
    fontSize: size,
    height: 1.18,
    letterSpacing: -.45,
  ),
);
Widget note(String text, {Color color = muted}) =>
    Text(text, style: TextStyle(color: color, height: 1.42, fontSize: 14));
Widget badge(String text, Color tone) => Align(
  alignment: Alignment.centerLeft,
  child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: tone.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      text,
      style: TextStyle(color: tone, fontWeight: FontWeight.w700, fontSize: 13),
    ),
  ),
);
Widget measure(String text, String value, double fraction, Color color) =>
    Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(text)),
              tag(value, navy),
            ],
          ),
          const SizedBox(height: 5),
          LinearProgressIndicator(
            value: fraction.clamp(0, 1),
            color: color,
            backgroundColor: line,
            minHeight: 8,
            borderRadius: BorderRadius.circular(8),
          ),
        ],
      ),
    );
Widget pathNode(IconData icon, String text) => Expanded(
  child: Column(
    children: [
      CircleAvatar(
        backgroundColor: Colors.white,
        foregroundColor: teal,
        child: Icon(icon),
      ),
      const SizedBox(height: 6),
      Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: navy, fontWeight: FontWeight.w700),
      ),
    ],
  ),
);
Widget journey(
  IconData a,
  String start,
  IconData b,
  String end, {
  bool viaHub = false,
}) => Container(
  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
  decoration: BoxDecoration(
    color: const Color(0xffedf7f5),
    borderRadius: BorderRadius.circular(14),
  ),
  child: Row(
    children: [
      pathNode(a, start),
      const Icon(Icons.arrow_forward_rounded, color: teal),
      if (viaHub) ...[
        pathNode(Icons.warehouse_outlined, 'Hub'),
        const Icon(Icons.arrow_forward_rounded, color: teal),
      ],
      pathNode(b, end),
    ],
  ),
);
Widget trail(List<(String, String, bool)> steps, {bool stopped = false}) =>
    Column(
      children: [
        for (int i = 0; i < steps.length; i++)
          Builder(
            builder: (_) {
              final (text, detail, done) = steps[i];
              final active = !done && (i == 0 || steps[i - 1].$3);
              final tone = done
                  ? teal
                  : active
                  ? (stopped ? red : amber)
                  : muted;
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Icon(
                          done
                              ? Icons.check_circle_rounded
                              : active
                              ? Icons.radio_button_checked
                              : Icons.circle_outlined,
                          color: tone,
                          size: 21,
                        ),
                        if (i < steps.length - 1)
                          Expanded(
                            child: Container(
                              color: done ? teal : line,
                              width: 2,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom: i == steps.length - 1 ? 0 : 16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              text,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: active ? tone : navy,
                                fontSize: 15,
                              ),
                            ),
                            if (detail.isNotEmpty) note(detail),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );

class _Ring extends CustomPainter {
  final List<(int, Color)> slices;
  _Ring(this.slices);
  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold<int>(0, (a, v) => a + v.$1);
    final paint = Paint()
      ..strokeWidth = 10
      ..style = PaintingStyle.stroke
      ..color = Colors.white24;
    final rect = (Offset.zero & size).deflate(6);
    if (total == 0) {
      canvas.drawOval(rect, paint);
      return;
    }
    double start = -pi / 2;
    for (final (count, color) in slices) {
      final span = 2 * pi * count / total;
      if (count > 0) {
        canvas.drawArc(
          rect,
          start,
          span == 2 * pi ? span : max(.001, span - .04),
          false,
          paint..color = color,
        );
      }
      start += span;
    }
  }

  @override
  bool shouldRepaint(_Ring oldDelegate) => true;
}

Widget ring(List<(String, int, Color)> values, String number, String caption) =>
    Row(
      children: [
        SizedBox.square(
          dimension: 98,
          child: CustomPaint(
            painter: _Ring([for (final v in values) (v.$2, v.$3)]),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    heading(number, color: Colors.white, size: 25),
                    Text(
                      caption,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            children: [
              for (final (name, n, color) in values)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.circle, size: 9, color: color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      tag('$n', Colors.white),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
Widget fold(String name, List<Widget> body, {IconData icon = Icons.history}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: PageStorageKey("details-$name"),
          shape: const Border(),
          leading: Icon(icon, color: teal),
          title: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w700, color: navy),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: body,
        ),
      ),
    );
