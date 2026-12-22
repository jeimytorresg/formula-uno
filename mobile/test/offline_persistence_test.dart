import 'dart:io';

import 'package:f1_telemetry/data/api_client.dart';
import 'package:f1_telemetry/data/local_db.dart';
import 'package:f1_telemetry/domain/models.dart';
import 'package:f1_telemetry/logic/app_controller.dart';
import 'package:f1_telemetry/logic/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// API que siempre falla: simula el modo avión.
class _OfflineApi implements RaceApi {
  @override
  Future<List<BatchResult>> postBatch(List<Lap> laps) =>
      throw const NetworkFailure('modo avión');

  @override
  Future<LeaderboardResponse> fetchLeaderboard(
    String trackId, {
    String? updatedAfter,
  }) => throw const NetworkFailure('modo avión');
}

Future<(AppController, LocalDb)> _openApp(String path) async {
  sqfliteFfiInit();
  final db = await LocalDb.open(path, factory: databaseFactoryFfi);
  final controller = AppController(
    db: db,
    sync: SyncService(
      db: db,
      api: _OfflineApi(),
      trackIds: const ['trk-costa'],
    ),
  );
  await controller.load();
  return (controller, db);
}

void main() {
  test('3 vueltas sin conexión sobreviven a cerrar y reabrir la app', () async {
    final dir = await Directory.systemTemp.createTemp('f1_offline_');
    final path = '${dir.path}/f1.db';

    var (app, db) = await _openApp(path);
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    app.selectDriver('drv-03');
    await app.recordLap(80000);
    await app.recordLap(75000);
    await app.recordLap(90000);
    expect(app.pendingCount, 3);

    // El intento de sincronizar falla y no pierde nada.
    await app.sync();
    expect(app.messageIsError, isTrue);
    expect(app.pendingCount, 3);

    // "Cerrar la app" y volver a abrirla sobre el mismo archivo.
    await db.close();
    (app, db) = await _openApp(path);
    expect(app.pendingCount, 3);
    expect(app.standings, hasLength(1));
    expect(app.standings.single.driverId, 'drv-03');
    expect(app.standings.single.bestLapMs, 75000);
    expect(app.standings.single.provisional, isTrue);
  });
}
