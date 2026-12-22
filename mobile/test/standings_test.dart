import 'package:f1_telemetry/domain/models.dart';
import 'package:f1_telemetry/logic/standings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

const _server = [
  ServerEntry(position: 1, driverId: 'drv-01', bestLapMs: 70000, points: 25),
  ServerEntry(position: 2, driverId: 'drv-02', bestLapMs: 71000, points: 18),
];

void main() {
  test('sin vueltas locales muestra la clasificación del servidor', () {
    final rows = mergeStandings(server: _server, localLaps: const []);
    expect(rows.map((r) => (r.driverId, r.points, r.provisional)), [
      ('drv-01', 25, false),
      ('drv-02', 18, false),
    ]);
  });

  test('una vuelta pendiente más rápida cambia posiciones y puntos como provisional', () {
    final rows = mergeStandings(
      server: _server,
      localLaps: [makeLap('x', driver: 'drv-02', lapMs: 69000)],
    );
    expect(rows.map((r) => (r.driverId, r.position, r.points, r.provisional)), [
      ('drv-02', 1, 25, true),
      ('drv-01', 2, 18, false),
    ]);
  });

  test('un piloto nuevo con vuelta pendiente aparece como provisional', () {
    final rows = mergeStandings(
      server: _server,
      localLaps: [makeLap('x', driver: 'drv-05', lapMs: 80000)],
    );
    expect(rows.last.driverId, 'drv-05');
    expect(rows.last.provisional, isTrue);
  });

  test('en empate de tiempo gana la fila del servidor', () {
    final rows = mergeStandings(
      server: _server,
      localLaps: [makeLap('x', driver: 'drv-02', lapMs: 70000)],
    );
    expect(rows.first.driverId, 'drv-01');
  });

  test('las rechazadas no cuentan y las synced no son provisionales', () {
    final rows = mergeStandings(
      server: _server,
      localLaps: [
        makeLap(
          'r',
          driver: 'drv-02',
          lapMs: 50000,
          status: SyncStatus.rejected,
        ),
        makeLap('s', driver: 'drv-02', lapMs: 69000, status: SyncStatus.synced),
      ],
    );
    expect(rows.first.driverId, 'drv-02');
    expect(rows.first.bestLapMs, 69000);
    expect(rows.first.provisional, isFalse);
  });

  test('el puesto 11 recibe 0 puntos', () {
    final laps = [
      for (var i = 1; i <= 12; i++)
        makeLap(
          'l$i',
          driver: 'drv-${i.toString().padLeft(2, '0')}',
          lapMs: 60000 + i * 100,
        ),
    ];
    final rows = mergeStandings(server: const [], localLaps: laps);
    expect(rows.map((r) => r.points), [
      25,
      18,
      15,
      12,
      10,
      8,
      6,
      4,
      2,
      1,
      0,
      0,
    ]);
  });
}
