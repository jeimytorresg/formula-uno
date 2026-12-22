import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/catalog.dart';
import '../data/local_db.dart';
import '../domain/models.dart';
import 'standings.dart';
import 'sync_service.dart';

/// Estado de la app. Las pantallas solo leen de aquí y llaman a sus métodos;
/// nunca tocan SQL ni HTTP.
class AppController extends ChangeNotifier {
  AppController({
    required this._db,
    required this._sync,
    this._uuid = const Uuid(),
    DateTime Function()? now,
    this.autoSyncDelay = const Duration(seconds: 2),
  }) : _now = now ?? DateTime.now;

  final LocalDb _db;
  final SyncService _sync;
  final Uuid _uuid;
  final DateTime Function() _now;

  /// Pausa antes de la sincronización automática: justo al volver la red,
  /// las primeras peticiones suelen fallar.
  final Duration autoSyncDelay;
  StreamSubscription<bool>? _connectivitySub;

  String driverId = drivers.first.id;
  String trackId = tracks.first.id;

  List<StandingRow> standings = const [];
  List<Lap> recentLaps = const [];
  int pendingCount = 0;
  DateTime? lastSync;
  bool syncing = false;

  /// Último mensaje para el usuario y si fue un error.
  String? message;
  bool messageIsError = false;

  Future<void> load() => _reload();

  void selectDriver(String id) {
    driverId = id;
    notifyListeners();
  }

  Future<void> selectTrack(String id) async {
    trackId = id;
    await _reload();
  }

  /// Guarda la vuelta al instante en SQLite, haya o no conexión.
  Future<Lap> recordLap(int lapMs) async {
    final lap = Lap(
      id: _uuid.v4(),
      driverId: driverId,
      trackId: trackId,
      lapMs: lapMs,
      recordedAt: _now().toUtc(),
    );
    await _db.insertLap(lap);
    message = 'Vuelta guardada: ${driverName(driverId)}.';
    messageIsError = false;
    await _reload();
    return lap;
  }

  /// Sincroniza solo cuando la conexión pasa de "sin red" a "con red" y hay
  /// vueltas pendientes. Funciona únicamente con la app abierta: no hay
  /// sincronización en segundo plano.
  void watchConnectivity(
    Stream<bool> onlineChanges, {
    bool initiallyOnline = true,
  }) {
    _connectivitySub?.cancel();
    var wasOnline = initiallyOnline;
    _connectivitySub = onlineChanges.listen((online) async {
      final cameBack = online && !wasOnline;
      wasOnline = online;
      if (!cameBack) return;
      await Future<void>.delayed(autoSyncDelay);
      await _reload();
      if (pendingCount > 0) await sync(automatic: true);
    });
  }

  Future<void> sync({bool automatic = false}) async {
    if (syncing) return;
    syncing = true;
    message = null;
    notifyListeners();
    try {
      final report = await _sync.sync();
      message =
          '${automatic ? 'Sincronización automática: ' : 'Sincronizado: '}'
          '${report.accepted} nuevas, ${report.duplicates} ya '
          'estaban, ${report.rejected} rechazadas.';
      messageIsError = report.rejected > 0;
    } on SyncException catch (e) {
      message = e.message;
      messageIsError = true;
    } finally {
      syncing = false;
      await _reload();
    }
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final server = await _db.leaderboardRows(trackId);
    final local = await _db.countableLapsForTrack(trackId);
    standings = mergeStandings(server: server, localLaps: local);
    recentLaps = await _db.recentLaps();
    pendingCount = await _db.pendingCount();
    lastSync = await _db.lastSync();
    notifyListeners();
  }
}
