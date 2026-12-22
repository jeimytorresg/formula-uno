import 'dart:async';

import 'package:f1_telemetry/data/api_client.dart';
import 'package:f1_telemetry/domain/models.dart';
import 'package:f1_telemetry/logic/app_controller.dart';
import 'package:f1_telemetry/logic/sync_service.dart';
import 'package:f1_telemetry/ui/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

/// API controlable: la petición queda en espera hasta que el test la libera.
class _GatedApi implements RaceApi {
  final gate = Completer<void>();

  @override
  Future<List<BatchResult>> postBatch(List<Lap> laps) async {
    await gate.future;
    throw const NetworkFailure('sin red');
  }

  @override
  Future<LeaderboardResponse> fetchLeaderboard(
    String trackId, {
    String? updatedAfter,
  }) => throw const NetworkFailure('sin red');
}

void main() {
  testWidgets('leaderboard: provisional, pendientes y botón Sincronizar', (
    tester,
  ) async {
    final api = _GatedApi();
    late AppController controller;
    await tester.runAsync(() async {
      final db = await openMemoryDb();
      addTearDown(db.close);
      controller = AppController(
        db: db,
        sync: SyncService(db: db, api: api, trackIds: const ['trk-costa']),
      );
      await controller.load();
      await controller.recordLap(75000);
    });

    await tester.pumpWidget(
      F1App(
        controller: controller,
        stageBuilder: (_, _, _) => const SizedBox(),
      ),
    );
    // Pantalla de carrera: el botón principal y la lista de vueltas.
    expect(find.text('Iniciar / Registrar vuelta'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('pendiente'), 200);
    expect(find.text('pendiente'), findsOneWidget);

    await tester.tap(find.text('Clasificación'));
    await tester.pumpAndSettle();
    expect(find.text('Vueltas pendientes: 1'), findsOneWidget);
    expect(find.text('Última sincronización: nunca'), findsOneWidget);
    expect(find.textContaining('provisional'), findsOneWidget);

    FilledButton syncButton() =>
        tester.widget<FilledButton>(find.byKey(const Key('sync-button')));
    expect(syncButton().onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('sync-button')));
    await tester.pump();
    expect(
      syncButton().onPressed,
      isNull,
      reason: 'desactivado al sincronizar',
    );
    expect(find.text('Sincronizando…'), findsOneWidget);

    // La red falla. El tap se ejecutó en la zona falsa del test, así que sus
    // continuaciones avanzan al alternar tiempo real (BD) y `pump`.
    api.gate.complete();
    final failure = find.textContaining('Sin conexión');
    for (var i = 0; i < 60 && failure.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(find.textContaining('Sin conexión'), findsOneWidget);
    expect(find.text('Vueltas pendientes: 1'), findsOneWidget);
    expect(syncButton().onPressed, isNotNull);
  });

  testWidgets('el escenario 3D recibe el circuito y el piloto elegidos', (
    tester,
  ) async {
    late AppController controller;
    await tester.runAsync(() async {
      final db = await openMemoryDb();
      addTearDown(db.close);
      controller = AppController(
        db: db,
        sync: SyncService(
          db: db,
          api: _GatedApi(),
          trackIds: const ['trk-costa'],
        ),
      );
      await controller.load();
    });

    final seen = <(String, String)>[];
    await tester.pumpWidget(
      F1App(
        controller: controller,
        stageBuilder: (_, track, driver) {
          seen.add((track, driver));
          return const SizedBox();
        },
      ),
    );
    expect(seen.last, ('trk-costa', 'drv-01'));

    controller.selectDriver('drv-02');
    await tester.pump();
    expect(seen.last, ('trk-costa', 'drv-02'));

    await tester.runAsync(() => controller.selectTrack('trk-desierto'));
    await tester.pump();
    expect(seen.last, ('trk-desierto', 'drv-02'));
  });
}
