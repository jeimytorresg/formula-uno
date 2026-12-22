import 'dart:async';

import '../data/api_client.dart';
import '../data/local_db.dart';

class SyncReport {
  const SyncReport({
    required this.accepted,
    required this.duplicates,
    required this.rejected,
    required this.leaderboardsUpdated,
  });

  final int accepted;
  final int duplicates;
  final int rejected;
  final int leaderboardsUpdated;

  int get sent => accepted + duplicates + rejected;
}

class SyncException implements Exception {
  const SyncException(this.message, {this.offline = false});
  final String message;

  /// `true` si el motivo fue la falta de conexión.
  final bool offline;
  @override
  String toString() => message;
}

/// Sincronización: sube vueltas pendientes y baja las clasificaciones.
/// No conoce widgets ni SQL concreto; solo `LocalDb` y `RaceApi`.
class SyncService {
  SyncService({
    required this._db,
    required this._api,
    required this._trackIds,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const int batchSize = 500;

  final LocalDb _db;
  final RaceApi _api;
  final List<String> _trackIds;
  final DateTime Function() _now;
  Future<SyncReport>? _inFlight;

  /// Si ya hay una sincronización en curso, devuelve esa misma: pulsar dos
  /// veces no envía dos lotes en paralelo.
  Future<SyncReport> sync() {
    return _inFlight ??= _run().whenComplete(() => _inFlight = null);
  }

  Future<SyncReport> _run() async {
    var accepted = 0;
    var duplicates = 0;
    var rejected = 0;
    var updated = 0;

    try {
      // 1) Subir pendientes en grupos de hasta 500. Cada grupo se aplica al
      //    terminar, así un fallo posterior no deshace lo ya confirmado.
      while (true) {
        final pending = await _db.pendingLaps(limit: batchSize);
        if (pending.isEmpty) break;

        final results = await _api.postBatch(pending);
        final sentIds = pending.map((l) => l.id).toSet();
        final relevant = results.where((r) => sentIds.contains(r.id)).toList();

        final changed = await _db.applyBatchResults(relevant);
        if (changed == 0) {
          // Evita un bucle infinito si el servidor no confirma nada útil.
          throw const SyncException(
            'El servidor no confirmó ninguna vuelta. Inténtalo de nuevo.',
          );
        }
        for (final r in relevant) {
          switch (r.status) {
            case 'accepted':
              accepted++;
            case 'duplicate':
              duplicates++;
            case 'rejected':
              rejected++;
          }
        }
      }

      // 2) Descargar la clasificación de cada circuito, de forma incremental.
      for (final trackId in _trackIds) {
        final after = await _db.serverTimeFor(trackId);
        final response = await _api.fetchLeaderboard(
          trackId,
          updatedAfter: after,
        );
        await _db.saveLeaderboard(
          trackId,
          response.changed ? response.entries : null,
          response.serverTime,
        );
        if (response.changed) updated++;
      }

      await _db.setLastSync(_now());
      return SyncReport(
        accepted: accepted,
        duplicates: duplicates,
        rejected: rejected,
        leaderboardsUpdated: updated,
      );
    } on NetworkFailure catch (e) {
      throw SyncException(
        'Sin conexión con el servidor. Tus vueltas pendientes siguen '
        'guardadas; vuelve a intentarlo cuando tengas red. (${e.message})',
        offline: true,
      );
    } on ApiFailure catch (e) {
      throw SyncException('${e.message}. Inténtalo de nuevo más tarde.');
    }
  }
}
