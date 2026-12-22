// Prueba de extremo a extremo contra un backend REAL. Se omite si no se indica
// la URL:  flutter test test/e2e_backend_test.dart --dart-define=E2E_API_URL=http://localhost:8080
import 'package:f1_telemetry/data/api_client.dart';
import 'package:f1_telemetry/domain/models.dart';
import 'package:f1_telemetry/logic/app_controller.dart';
import 'package:f1_telemetry/logic/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers.dart';

const _url = String.fromEnvironment('E2E_API_URL');

void main() {
  test('3 vueltas offline -> Sincronizar -> synced y presentes en GET /leaderboard', () async {
    final db = await openMemoryDb();
    addTearDown(db.close);
    final client = http.Client();
    addTearDown(client.close);
    final api = HttpRaceApi(_url, client);
    final controller = AppController(
      db: db,
      sync: SyncService(db: db, api: api, trackIds: const ['trk-montana']),
    );

    // Piloto y circuito poco usados para no chocar con otras pruebas manuales.
    controller.selectDriver('drv-12');
    await controller.selectTrack('trk-montana');
    final ms = 61000 + DateTime.now().millisecond; // distinto en cada ejecución
    await controller.recordLap(ms + 3000);
    await controller.recordLap(ms);
    await controller.recordLap(ms + 6000);
    expect(controller.pendingCount, 3);

    await controller.sync();
    expect(controller.messageIsError, isFalse, reason: controller.message);
    expect(controller.pendingCount, 0);
    for (final lap in controller.recentLaps) {
      expect(lap.syncStatus, SyncStatus.synced);
    }

    final remote = await api.fetchLeaderboard('trk-montana');
    final mine = remote.entries.firstWhere((e) => e.driverId == 'drv-12');
    expect(mine.bestLapMs, lessThanOrEqualTo(ms));

    // Segunda sincronización: nada pendiente, sin duplicados ni errores.
    await controller.sync();
    expect(controller.messageIsError, isFalse, reason: controller.message);
  }, skip: _url.isEmpty ? 'define E2E_API_URL para ejecutarla' : false);
}
