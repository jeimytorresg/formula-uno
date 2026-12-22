import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';

/// Trazado cerrado del circuito, vista desde arriba. Es la misma curva que
/// genera `tools/blender/make_assets.py` (`track_points`), en coordenadas del
/// modelo (x a la derecha, y hacia arriba).
List<Offset> trackOutline(Track track, {int count = 48}) {
  final points = <Offset>[];
  for (var i = 0; i < count; i++) {
    final t = 2 * math.pi * i / count;
    final r =
        1.0 +
        0.16 * math.sin(2 * t + track.phase) +
        0.1 * math.cos(3 * t - track.phase);
    points.add(
      Offset(1.75 * track.stretch * r * math.cos(t), 1.25 * r * math.sin(t)),
    );
  }
  return points;
}

/// Punto del trazado tras recorrer la fracción [progress] (0 a 1) de su
/// longitud, a velocidad constante.
Offset pointAlong(List<Offset> outline, double progress) {
  final n = outline.length;
  final lengths = <double>[
    for (var i = 0; i < n; i++) (outline[(i + 1) % n] - outline[i]).distance,
  ];
  final total = lengths.fold<double>(0, (a, b) => a + b);
  var remaining = (progress - progress.floorToDouble()) * total;
  if (progress >= 1) remaining = total; // termina justo en la meta
  for (var i = 0; i < n; i++) {
    if (remaining <= lengths[i]) {
      final f = lengths[i] == 0 ? 0.0 : remaining / lengths[i];
      return Offset.lerp(outline[i], outline[(i + 1) % n], f)!;
    }
    remaining -= lengths[i];
  }
  return outline.first;
}

/// Pista grande con un punto rojo (el auto) que la recorre según [progress].
class TrackRunView extends StatelessWidget {
  const TrackRunView({super.key, required this.track, required this.progress});

  final Track track;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF14161A),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Semantics(
        label: 'Mapa de ${track.name} con el auto en pista',
        child: CustomPaint(
          painter: _TrackPainter(trackOutline(track), progress),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.outline, this.progress);

  final List<Offset> outline;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    // Ajusta el trazado al lienzo dejando margen, y voltea y (en pantalla crece hacia abajo).
    final minX = outline.map((p) => p.dx).reduce(math.min);
    final maxX = outline.map((p) => p.dx).reduce(math.max);
    final minY = outline.map((p) => p.dy).reduce(math.min);
    final maxY = outline.map((p) => p.dy).reduce(math.max);
    const margin = 28.0;
    final scale = math.min(
      (size.width - 2 * margin) / (maxX - minX),
      (size.height - 2 * margin) / (maxY - minY),
    );
    final cx = (minX + maxX) / 2;
    final cy = (minY + maxY) / 2;
    Offset toScreen(Offset p) => Offset(
      size.width / 2 + (p.dx - cx) * scale,
      size.height / 2 - (p.dy - cy) * scale,
    );

    final path = Path()
      ..moveTo(toScreen(outline.first).dx, toScreen(outline.first).dy);
    for (final p in outline.skip(1)) {
      final s = toScreen(p);
      path.lineTo(s.dx, s.dy);
    }
    path.close();

    final width = 0.5 * scale; // mismo ancho relativo que la maqueta
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width + 6
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white24,
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF2B2F36),
    );

    // Línea de meta en el primer punto.
    final start = toScreen(outline.first);
    canvas.drawCircle(start, width * 0.35, Paint()..color = Colors.white);

    // El auto.
    final car = toScreen(pointAlong(outline, progress));
    canvas.drawCircle(
      car,
      14,
      Paint()
        ..color = Colors.redAccent.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(car, 8, Paint()..color = const Color(0xFFE81414));
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.progress != progress || old.outline != outline;
}
