import '../domain/models.dart';

/// Mismos puntos que el backend (posiciones 1.ª a 10.ª; después, 0).
const List<int> pointsByPosition = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

/// Combina la última clasificación descargada con las vueltas locales.
///
/// - Las filas del servidor cuentan como más antiguas que cualquier vuelta
///   local: si hay empate de tiempo, gana la del servidor.
/// - Una vuelta `pending` que mejora al piloto se marca como provisional.
/// - Las vueltas `synced` también se consideran: el servidor ya las tiene,
///   aunque la clasificación descargada todavía no las refleje.
List<StandingRow> mergeStandings({
  required List<ServerEntry> server,
  required List<Lap> localLaps,
}) {
  final best = <String, _Best>{
    for (final e in server)
      e.driverId: _Best(
        e.driverId,
        e.bestLapMs,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        provisional: false,
      ),
  };

  for (final lap in localLaps) {
    if (lap.syncStatus == SyncStatus.rejected) continue;
    final candidate = _Best(
      lap.driverId,
      lap.lapMs,
      lap.recordedAt,
      provisional: lap.syncStatus == SyncStatus.pending,
    );
    final current = best[lap.driverId];
    if (current == null || candidate.isBetterThan(current)) {
      best[lap.driverId] = candidate;
    }
  }

  final ordered = best.values.toList()..sort(_Best.compare);
  return [
    for (var i = 0; i < ordered.length; i++)
      StandingRow(
        position: i + 1,
        driverId: ordered[i].driverId,
        bestLapMs: ordered[i].lapMs,
        points: i < pointsByPosition.length ? pointsByPosition[i] : 0,
        provisional: ordered[i].provisional,
      ),
  ];
}

class _Best {
  _Best(
    this.driverId,
    this.lapMs,
    this.recordedAt, {
    required this.provisional,
  });

  final String driverId;
  final int lapMs;
  final DateTime recordedAt;
  final bool provisional;

  bool isBetterThan(_Best other) => compare(this, other) < 0;

  static int compare(_Best a, _Best b) {
    final byTime = a.lapMs.compareTo(b.lapMs);
    if (byTime != 0) return byTime;
    final byDate = a.recordedAt.compareTo(b.recordedAt);
    if (byDate != 0) return byDate;
    return a.driverId.compareTo(b.driverId);
  }
}
