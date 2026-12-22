import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import 'car_viewer.dart';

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

// Cámara fija sobre la maqueta: mira hacia abajo, al centro de la pista.
// Alto de la superficie de la pista en el modelo (BASE_TOP + 0.015 en el script).
const double _roadHeight = 0.215;
const double _cameraDistance =
    11.0; // metros del modelo, desde la cámara al centro
const double _fovDegrees = 30;

/// Circuito en 3D visto desde arriba (la maqueta de siempre, sin poder moverla),
/// con la línea de meta a cuadros y un punto rojo (el auto) que lo recorre.
class TrackRunView extends StatelessWidget {
  const TrackRunView({super.key, required this.track, required this.progress});

  final Track track;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ColoredBox(
        color: const Color(0xFF14161A),
        child: Semantics(
          label: 'Mapa de ${track.name} con el auto en pista',
          child: ModelView(
            src: track.modelAsset,
            alt: track.name,
            interactive: false,
            autoRotate: false,
            cameraOrbit: '0deg 0deg ${_cameraDistance}m',
            cameraTarget: '0m ${_roadHeight}m 0m',
            fieldOfView: '${_fovDegrees}deg',
            fallback: Center(child: Icon(Icons.route, size: 48)),
            overlay: CustomPaint(
              painter: _RunPainter(trackOutline(track), progress),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

class _RunPainter extends CustomPainter {
  _RunPainter(this.outline, this.progress);

  final List<Offset> outline;
  final double progress;

  static const double roadWidth = 0.5; // igual que en la maqueta

  @override
  void paint(Canvas canvas, Size size) {
    // Proyección de la cámara fija: píxeles por unidad del modelo.
    final unit =
        (size.height / 2) /
        (_cameraDistance * math.tan(_fovDegrees * math.pi / 360));
    Offset toScreen(Offset p) =>
        Offset(size.width / 2 + p.dx * unit, size.height / 2 - p.dy * unit);

    _checkeredLine(canvas, toScreen, unit);

    final car = toScreen(pointAlong(outline, progress));
    canvas.drawCircle(
      car,
      14,
      Paint()
        ..color = Colors.redAccent.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(car, 8, Paint()..color = const Color(0xFFE81414));
    canvas.drawCircle(
      car,
      8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
  }

  /// Línea de meta a cuadros, cruzando la pista en el punto de salida.
  void _checkeredLine(
    Canvas canvas,
    Offset Function(Offset) toScreen,
    double unit,
  ) {
    final a = toScreen(outline[0]);
    final b = toScreen(outline[1]);
    final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
    const columns = 6; // a lo ancho de la pista
    const rows = 2;
    final cell = roadWidth * unit / columns;
    canvas.save();
    canvas.translate(a.dx, a.dy);
    canvas.rotate(angle);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        canvas.drawRect(
          Rect.fromLTWH(
            (r - rows / 2) * cell,
            (c - columns / 2) * cell,
            cell,
            cell,
          ),
          Paint()..color = (r + c).isEven ? Colors.white : Colors.black,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RunPainter old) => old.progress != progress;
}
