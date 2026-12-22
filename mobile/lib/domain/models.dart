enum SyncStatus {
  pending,
  synced,
  rejected;

  static SyncStatus parse(String value) =>
      SyncStatus.values.firstWhere((s) => s.name == value);
}

class Lap {
  const Lap({
    required this.id,
    required this.driverId,
    required this.trackId,
    required this.lapMs,
    required this.recordedAt,
    this.syncStatus = SyncStatus.pending,
    this.rejectReason,
  });

  final String id;
  final String driverId;
  final String trackId;
  final int lapMs;
  final DateTime recordedAt;
  final SyncStatus syncStatus;
  final String? rejectReason;

  /// Cuerpo que espera el backend. `received_at` no se envía: lo pone el servidor.
  Map<String, Object> toApiJson() => {
    'id': id,
    'driver_id': driverId,
    'track_id': trackId,
    'lap_ms': lapMs,
    'recorded_at': recordedAt.toUtc().toIso8601String(),
  };

  Map<String, Object?> toRow() => {
    ...toApiJson(),
    'sync_status': syncStatus.name,
    'reject_reason': rejectReason,
  };

  factory Lap.fromRow(Map<String, Object?> row) => Lap(
    id: row['id']! as String,
    driverId: row['driver_id']! as String,
    trackId: row['track_id']! as String,
    lapMs: row['lap_ms']! as int,
    recordedAt: DateTime.parse(row['recorded_at']! as String),
    syncStatus: SyncStatus.parse(row['sync_status']! as String),
    rejectReason: row['reject_reason'] as String?,
  );
}

/// Fila de clasificación tal y como la devuelve el servidor.
class ServerEntry {
  const ServerEntry({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;

  factory ServerEntry.fromJson(Map<String, dynamic> json) => ServerEntry(
    position: json['position'] as int,
    driverId: json['driver_id'] as String,
    bestLapMs: json['best_lap_ms'] as int,
    points: json['points'] as int,
  );
}

/// Fila que se muestra: clasificación del servidor + vueltas locales.
class StandingRow {
  const StandingRow({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
    required this.provisional,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;

  /// `true` si el mejor tiempo viene de una vuelta local aún sin sincronizar.
  final bool provisional;
}

class BatchResult {
  const BatchResult({required this.id, required this.status, this.reason});

  final String id;

  /// `accepted`, `duplicate` o `rejected`.
  final String status;
  final String? reason;

  factory BatchResult.fromJson(Map<String, dynamic> json) => BatchResult(
    id: json['id'] as String,
    status: json['status'] as String,
    reason: json['reason'] as String?,
  );
}

class LeaderboardResponse {
  const LeaderboardResponse({
    required this.trackId,
    required this.changed,
    required this.serverTime,
    required this.entries,
  });

  final String trackId;
  final bool changed;

  /// Se guarda tal cual llega y se reenvía como `updated_after`: así la
  /// sincronización no depende del reloj del teléfono.
  final String serverTime;
  final List<ServerEntry> entries;

  factory LeaderboardResponse.fromJson(Map<String, dynamic> json) =>
      LeaderboardResponse(
        trackId: json['track_id'] as String,
        changed: json['changed'] as bool,
        serverTime: json['server_time'] as String,
        entries: (json['entries'] as List<dynamic>)
            .map((e) => ServerEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
