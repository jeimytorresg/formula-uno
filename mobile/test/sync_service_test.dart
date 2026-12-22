import 'dart:convert';

import 'package:f1_telemetry/data/api_client.dart';
import 'package:f1_telemetry/data/local_db.dart';
import 'package:f1_telemetry/domain/models.dart';
import 'package:f1_telemetry/logic/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers.dart';

const _tracks = ['trk-costa', 'trk-montana'];

String _leaderboardJson(
  String track, {
  bool changed = true,
  String time = 'T1',
}) => jsonEncode({
  'track_id': track,
  'changed': changed,
  'server_time': time,
  'entries': changed
      ? [
          {
            'position': 1,
            'driver_id': 'drv-01',
            'best_lap_ms': 70000,
            'points': 25,
          },
        ]
      : [],
});

http.Response _json(String body, [int status = 200]) =>
    http.Response(body, status, headers: {'content-type': 'application/json'});

void main() {
  late LocalDb db;

  setUp(() async {
    db = await openMemoryDb();
  });
  tearDown(() => db.close());

  SyncService serviceWith(MockClientHandler handler) => SyncService(
    db: db,
    api: HttpRaceApi('http://api.test', MockClient(handler)),
    trackIds: _tracks,
    now: () => DateTime.utc(2026, 2, 2),
  );

  test(
    'éxito: las pendientes pasan a synced y se guarda la clasificación',
    () async {
      await db.insertLap(makeLap('a'));
      await db.insertLap(makeLap('b', minute: 1));
      final service = serviceWith((request) async {
        if (request.url.path == '/sync/batch') {
          final sent = (jsonDecode(request.body)['laps'] as List).map(
            (l) => l['id'],
          );
          return _json(
            jsonEncode({
              'results': [
                for (final id in sent) {'id': id, 'status': 'accepted'},
              ],
            }),
          );
        }
        return _json(
          _leaderboardJson(request.url.queryParameters['track_id']!),
        );
      });

      final report = await service.sync();

      expect(report.accepted, 2);
      expect(await db.pendingCount(), 0);
      expect((await db.lapById('a'))!.syncStatus, SyncStatus.synced);
      expect((await db.leaderboardRows('trk-costa')).single.points, 25);
      expect(await db.serverTimeFor('trk-costa'), 'T1');
      expect(await db.lastSync(), DateTime.utc(2026, 2, 2));
    },
  );

  test('rechazo parcial: accepted/duplicate -> synced, rejected -> rejected con motivo', () async {
    await db.insertLap(makeLap('ok'));
    await db.insertLap(makeLap('dup', minute: 1));
    await db.insertLap(makeLap('bad', minute: 2, lapMs: 1000));
    final service = serviceWith((request) async {
      if (request.url.path == '/sync/batch') {
        return _json(
          jsonEncode({
            'results': [
              {'id': 'ok', 'status': 'accepted'},
              {'id': 'dup', 'status': 'duplicate'},
              {'id': 'bad', 'status': 'rejected', 'reason': 'lap_too_fast'},
            ],
          }),
        );
      }
      return _json(_leaderboardJson(request.url.queryParameters['track_id']!));
    });

    final report = await service.sync();

    expect((report.accepted, report.duplicates, report.rejected), (1, 1, 1));
    expect((await db.lapById('ok'))!.syncStatus, SyncStatus.synced);
    expect((await db.lapById('dup'))!.syncStatus, SyncStatus.synced);
    final bad = (await db.lapById('bad'))!;
    expect(bad.syncStatus, SyncStatus.rejected);
    expect(bad.rejectReason, 'lap_too_fast');
    expect(await db.pendingCount(), 0);
  });

  test('fallo de red: las vueltas siguen pending y se puede reintentar sin duplicar', () async {
    await db.insertLap(makeLap('a'));
    var online = false;
    final sentBatches = <List<String>>[];
    final service = serviceWith((request) async {
      if (!online) throw http.ClientException('sin red');
      if (request.url.path == '/sync/batch') {
        final ids = [
          for (final l in jsonDecode(request.body)['laps'] as List)
            l['id'] as String,
        ];
        sentBatches.add(ids);
        return _json(
          jsonEncode({
            'results': [
              for (final id in ids) {'id': id, 'status': 'accepted'},
            ],
          }),
        );
      }
      return _json(_leaderboardJson(request.url.queryParameters['track_id']!));
    });

    await expectLater(
      service.sync(),
      throwsA(isA<SyncException>().having((e) => e.offline, 'offline', true)),
    );
    expect(await db.pendingCount(), 1);
    expect((await db.lapById('a'))!.syncStatus, SyncStatus.pending);

    online = true;
    await service.sync();
    expect(await db.pendingCount(), 0);
    // El mismo id viajó una sola vez al servidor con éxito: no hay duplicados.
    expect(sentBatches, [
      ['a'],
    ]);
  });

  test('envía las pendientes en grupos de 500', () async {
    for (var i = 0; i < 1001; i++) {
      await db.insertLap(makeLap('lap-${i.toString().padLeft(4, '0')}'));
    }
    final sizes = <int>[];
    final service = serviceWith((request) async {
      if (request.url.path == '/sync/batch') {
        final laps = jsonDecode(request.body)['laps'] as List;
        sizes.add(laps.length);
        return _json(
          jsonEncode({
            'results': [
              for (final l in laps) {'id': l['id'], 'status': 'accepted'},
            ],
          }),
        );
      }
      return _json(_leaderboardJson(request.url.queryParameters['track_id']!));
    });

    await service.sync();

    expect(sizes, [500, 500, 1]);
    expect(await db.pendingCount(), 0);
  });

  test(
    'la segunda sincronización pide solo cambios con el server_time guardado',
    () async {
      final seenAfter = <String?>[];
      var changed = true;
      final service = serviceWith((request) async {
        if (request.url.path == '/leaderboard') {
          seenAfter.add(request.url.queryParameters['updated_after']);
          final track = request.url.queryParameters['track_id']!;
          return _json(
            _leaderboardJson(
              track,
              changed: changed,
              time: changed ? 'T1' : 'T2',
            ),
          );
        }
        return _json('{"results": []}');
      });

      await service.sync(); // sin pendientes: solo descarga
      changed = false;
      await service.sync();

      expect(seenAfter, [null, null, 'T1', 'T1']);
      // "sin cambios" conserva las filas y avanza el server_time.
      expect((await db.leaderboardRows('trk-costa')).length, 1);
      expect(await db.serverTimeFor('trk-costa'), 'T2');
    },
  );

  test(
    'error del servidor (500): se informa y las vueltas siguen pending',
    () async {
      await db.insertLap(makeLap('a'));
      final service = serviceWith(
        (request) async =>
            _json('{"error":{"code":"internal_error","message":"boom"}}', 500),
      );

      await expectLater(service.sync(), throwsA(isA<SyncException>()));
      expect(await db.pendingCount(), 1);
    },
  );
}
