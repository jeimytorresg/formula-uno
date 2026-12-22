import 'package:sqflite/sqflite.dart';

import '../domain/models.dart';

/// Único sitio con SQL de la app. Los widgets y la lógica hablan con esta clase.
class LocalDb {
  LocalDb._(this._db);

  final Database _db;

  static Future<LocalDb> open(String path, {DatabaseFactory? factory}) async {
    final db = await (factory ?? databaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(version: 1, onCreate: _onCreate),
    );
    return LocalDb._(db);
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE laps (
        id TEXT PRIMARY KEY,
        driver_id TEXT NOT NULL,
        track_id TEXT NOT NULL,
        lap_ms INTEGER NOT NULL,
        recorded_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        reject_reason TEXT
      )''');
    await db.execute(
      'CREATE INDEX laps_status_idx ON laps (sync_status, recorded_at)',
    );
    await db.execute('''
      CREATE TABLE leaderboard_rows (
        track_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        driver_id TEXT NOT NULL,
        best_lap_ms INTEGER NOT NULL,
        points INTEGER NOT NULL,
        PRIMARY KEY (track_id, driver_id)
      )''');
    await db.execute('''
      CREATE TABLE sync_state (
        track_id TEXT PRIMARY KEY,
        server_time TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )''');
  }

  Future<void> close() => _db.close();

  // --- Vueltas ---

  Future<void> insertLap(Lap lap) => _db.insert('laps', lap.toRow());

  Future<List<Lap>> pendingLaps({int limit = 500}) async {
    final rows = await _db.query(
      'laps',
      where: 'sync_status = ?',
      whereArgs: [SyncStatus.pending.name],
      orderBy: 'recorded_at, id',
      limit: limit,
    );
    return rows.map(Lap.fromRow).toList();
  }

  Future<int> pendingCount() async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM laps WHERE sync_status = ?',
      [SyncStatus.pending.name],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Vueltas de un circuito que cuentan para la clasificación provisional.
  Future<List<Lap>> countableLapsForTrack(String trackId) async {
    final rows = await _db.query(
      'laps',
      where: 'track_id = ? AND sync_status IN (?, ?)',
      whereArgs: [trackId, SyncStatus.pending.name, SyncStatus.synced.name],
    );
    return rows.map(Lap.fromRow).toList();
  }

  Future<List<Lap>> recentLaps({int limit = 20}) async {
    final rows = await _db.query(
      'laps',
      orderBy: 'recorded_at DESC',
      limit: limit,
    );
    return rows.map(Lap.fromRow).toList();
  }

  Future<Lap?> lapById(String id) async {
    final rows = await _db.query('laps', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Lap.fromRow(rows.first);
  }

  /// Aplica los resultados de un lote en una sola transacción.
  /// Devuelve cuántas vueltas cambiaron de estado.
  Future<int> applyBatchResults(List<BatchResult> results) {
    return _db.transaction((txn) async {
      var changed = 0;
      for (final result in results) {
        final Map<String, Object?> values;
        switch (result.status) {
          case 'accepted':
          case 'duplicate':
            values = {
              'sync_status': SyncStatus.synced.name,
              'reject_reason': null,
            };
          case 'rejected':
            values = {
              'sync_status': SyncStatus.rejected.name,
              'reject_reason': result.reason ?? 'rejected',
            };
          default:
            continue; // Estado desconocido: la vuelta sigue pendiente.
        }
        changed += await txn.update(
          'laps',
          values,
          where: 'id = ? AND sync_status = ?',
          whereArgs: [result.id, SyncStatus.pending.name],
        );
      }
      return changed;
    });
  }

  // --- Clasificación descargada ---

  Future<List<ServerEntry>> leaderboardRows(String trackId) async {
    final rows = await _db.query(
      'leaderboard_rows',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'position',
    );
    return rows
        .map(
          (r) => ServerEntry(
            position: r['position']! as int,
            driverId: r['driver_id']! as String,
            bestLapMs: r['best_lap_ms']! as int,
            points: r['points']! as int,
          ),
        )
        .toList();
  }

  Future<String?> serverTimeFor(String trackId) async {
    final rows = await _db.query(
      'sync_state',
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    return rows.isEmpty ? null : rows.first['server_time']! as String;
  }

  /// Guarda la clasificación y el nuevo `server_time` en una misma transacción:
  /// si fallara a medias, no puede quedar un `server_time` nuevo con filas viejas.
  /// Con `entries == null` (servidor: sin cambios) solo avanza el `server_time`.
  Future<void> saveLeaderboard(
    String trackId,
    List<ServerEntry>? entries,
    String serverTime,
  ) {
    return _db.transaction((txn) async {
      if (entries != null) {
        await txn.delete(
          'leaderboard_rows',
          where: 'track_id = ?',
          whereArgs: [trackId],
        );
        for (final entry in entries) {
          await txn.insert('leaderboard_rows', {
            'track_id': trackId,
            'position': entry.position,
            'driver_id': entry.driverId,
            'best_lap_ms': entry.bestLapMs,
            'points': entry.points,
          });
        }
      }
      await txn.insert('sync_state', {
        'track_id': trackId,
        'server_time': serverTime,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  // --- Metadatos ---

  Future<void> setLastSync(DateTime when) => _db.insert('meta', {
    'key': 'last_sync_at',
    'value': when.toUtc().toIso8601String(),
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<DateTime?> lastSync() async {
    final rows = await _db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['last_sync_at'],
    );
    return rows.isEmpty ? null : DateTime.parse(rows.first['value']! as String);
  }
}
