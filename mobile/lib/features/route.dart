part of '../main.dart';

/// Locations are the branch simulator's grid, never live GPS.
class _RoutePlot extends StatelessWidget {
  const _RoutePlot(this.view, this.route);
  final CaseView view;
  final Json route;
  @override
  Widget build(BuildContext context) {
    final points = <(Offset, bool, String)>[];
    for (final id in route.keys) {
      final xy = view.s.orders[id]?['xy'];
      if (xy is List && xy.length == 2) {
        points.add((
          Offset((xy[0] as num).toDouble(), (xy[1] as num).toDouble()),
          view.ids.contains(id),
          '${points.length + 1}',
        ));
      }
    }
    if (points.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Semantics(
            label: 'Planned route in stop order: ${route.keys.join(", ")}',
            child: CustomPaint(
              size: const Size(double.infinity, 180),
              painter: _Stops(points),
            ),
          ),
        ),
        gap,
        note('Simulated route · Teal stops belong to this case.'),
      ],
    );
  }
}

class _Stops extends CustomPainter {
  _Stops(this.stops);
  final List<(Offset, bool, String)> stops;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xffedf3f7);
    canvas.drawRect(Offset.zero & size, paint);
    paint
      ..color = Colors.white
      ..strokeWidth = 3;
    for (double x = 10; x < size.width; x += 38) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 10; y < size.height; y += 38) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    final xs = stops.map((s) => s.$1.dx), ys = stops.map((s) => s.$1.dy);
    double axis(double v, Iterable<double> values, double span) {
      final lo = values.reduce(min), hi = values.reduce(max);
      return hi == lo ? span / 2 : 20 + (v - lo) * (span - 40) / (hi - lo);
    }

    final positions = [
      for (final stop in stops)
        Offset(
          axis(stop.$1.dx, xs, size.width),
          size.height - axis(stop.$1.dy, ys, size.height),
        ),
    ];
    final path = Path()..addPolygon(positions, false);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..color = Colors.white;
    canvas.drawPath(path, paint);
    paint
      ..strokeWidth = 3
      ..color = const Color(0xff7795aa);
    canvas.drawPath(path, paint);
    paint.style = PaintingStyle.fill;
    for (int i = 0; i < positions.length; i++) {
      final position = positions[i];
      canvas.drawCircle(position, 15, paint..color = Colors.white);
      canvas.drawCircle(position, 13, paint..color = stops[i].$2 ? teal : navy);
      final text = TextPainter(
        text: TextSpan(
          text: stops[i].$3,
          style: const TextStyle(
            fontFamily: 'Roboto',
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, position - Offset(text.width / 2, text.height / 2));
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(_Stops oldDelegate) => true;
}
