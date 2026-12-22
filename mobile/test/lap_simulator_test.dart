import 'dart:math';

import 'package:f1_telemetry/logic/format.dart';
import 'package:f1_telemetry/logic/lap_simulator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'la vuelta simulada termina con un tiempo entre 60000 y 95000 ms',
    () async {
      final sim = LapSimulator(
        random: Random(1),
        duration: const Duration(milliseconds: 120),
        tick: const Duration(milliseconds: 10),
      );
      final result = await sim.start();
      expect(result, inInclusiveRange(60000, 95000));
      expect(sim.displayMs, result);
      expect(sim.running, isFalse);
      sim.dispose();
    },
  );

  test('no se puede iniciar otra vuelta mientras corre una', () async {
    final sim = LapSimulator(
      duration: const Duration(milliseconds: 100),
      tick: const Duration(milliseconds: 10),
    );
    final first = sim.start();
    expect(await sim.start(), isNull);
    expect(await first, isNotNull);
    sim.dispose();
  });

  test('formatLapTime', () {
    expect(formatLapTime(83456), '1:23.456');
    expect(formatLapTime(60005), '1:00.005');
  });
}
