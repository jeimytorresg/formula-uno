import 'package:f1_telemetry/data/catalog.dart';
import 'package:f1_telemetry/ui/track_run_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el punto empieza y termina en la meta y avanza por el trazado', () {
    for (final track in tracks) {
      final outline = trackOutline(track);
      expect(pointAlong(outline, 0), outline.first);
      expect((pointAlong(outline, 1) - outline.first).distance, lessThan(1e-9));
      final mid = pointAlong(outline, 0.5);
      expect((mid - outline.first).distance, greaterThan(0.5));
    }
  });

  test('el punto siempre queda sobre el trazado (velocidad constante)', () {
    final outline = trackOutline(tracks.first);
    var previous = pointAlong(outline, 0);
    var maxStep = 0.0;
    for (var i = 1; i <= 200; i++) {
      final p = pointAlong(outline, i / 200);
      maxStep = maxStep < (p - previous).distance
          ? (p - previous).distance
          : maxStep;
      previous = p;
    }
    expect(maxStep, lessThan(0.2));
  });
}
