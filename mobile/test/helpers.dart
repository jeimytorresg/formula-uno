import 'package:f1_telemetry/data/local_db.dart';
import 'package:f1_telemetry/domain/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<LocalDb> openMemoryDb() {
  sqfliteFfiInit();
  return LocalDb.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
}

Lap makeLap(
  String id, {
  String driver = 'drv-01',
  String track = 'trk-costa',
  int lapMs = 70000,
  int minute = 0,
  SyncStatus status = SyncStatus.pending,
}) => Lap(
  id: id,
  driverId: driver,
  trackId: track,
  lapMs: lapMs,
  recordedAt: DateTime.utc(2026, 1, 1, 12, minute),
  syncStatus: status,
);
