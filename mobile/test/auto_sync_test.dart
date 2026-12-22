import 'dart:async';

import 'package:f1_telemetry/data/api_client.dart';
import 'package:f1_telemetry/data/local_db.dart';
import 'package:f1_telemetry/domain/models.dart';
import 'package:f1_telemetry/logic/app_controller.dart';
import 'package:f1_telemetry/logic/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class _CountingApi implements RaceApi {
  int batches = 0;

  @override
  Future<List<BatchResult>> postBatch(List<Lap> laps) async {
    batches++;
    return [for (final l in laps) BatchResult(id: l.id, status: 'accepted')];
  }

  @override
  Future<LeaderboardResponse> fetchLeaderboard(
    String trackId, {
    String? updatedAfter,
  }) async => LeaderboardResponse(
    trackId: trackId,
    changed: false,
    serverTime: 'T',
    entries: const [],
  );
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 500 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late LocalDb db;
  late _CountingApi api;
  late AppController app;
  late StreamController<bool> network;

  setUp(() async {
    db = await openMemoryDb();
    api = _CountingApi();
    app = AppController(
      db: db,
      sync: SyncService(db: db, api: api, trackIds: const ['trk-costa']),
      autoSyncDelay: Duration.zero,
    );
    network = StreamController<bool>();
    await app.load();
  });

  tearDown(() async {
    app.dispose();
    await network.close();
    await db.close();
  });

  test('al volver la red sincroniza solas las vueltas pendientes', () async {
    app.watchConnectivity(network.stream);
    await app.recordLap(80000);
    expect(app.pendingCount, 1);

    network.add(false); // se va la red: no hace nada
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(api.batches, 0);

    network.add(true); // vuelve
    await _until(() => app.pendingCount == 0 && !app.syncing);

    expect(api.batches, 1);
    expect(app.pendingCount, 0);
    expect(app.message, startsWith('Sincronización automática'));
  });

  test('no sincroniza si no había red antes o no hay pendientes', () async {
    app.watchConnectivity(network.stream);
    network.add(true); // ya estaba online: no es una reconexión
    await app.recordLap(80000);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(api.batches, 0);
    expect(app.pendingCount, 1);

    await app.sync(); // la deja sincronizada a mano
    network.add(false);
    network.add(true); // reconexión sin pendientes
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(api.batches, 1, reason: 'solo el envío manual');
  });

  test('si arranca sin red, sincroniza al conseguirla', () async {
    app.watchConnectivity(network.stream, initiallyOnline: false);
    await app.recordLap(80000);
    network.add(true);
    await _until(() => app.pendingCount == 0 && !app.syncing);
    expect(api.batches, 1);
  });
}
