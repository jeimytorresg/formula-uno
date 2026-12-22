import 'dart:io';

import 'package:f1_telemetry/data/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('los identificadores coinciden con la migración del backend', () {
    final sql = File('../backend/migrations/0001_init.sql').readAsStringSync();
    final sqlDrivers = RegExp(r"\('(drv-\d+)'")
        .allMatches(sql)
        .map((m) => m[1]!);
    final sqlTracks = RegExp(r"\('(trk-[a-z]+)'")
        .allMatches(sql)
        .map((m) => m[1]!);

    expect(drivers.map((d) => d.id).toList(), sqlDrivers.toList());
    expect(tracks.map((t) => t.id).toList(), sqlTracks.toList());
    expect(drivers, hasLength(12));
  });

  test(
    'cada modelo 3D existe, es un GLB válido y está declarado en pubspec',
    () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final assets = {
        'assets/models/car.glb',
        for (final d in drivers) d.modelAsset,
        for (final t in tracks) t.modelAsset,
      };

      for (final asset in assets) {
        final file = File(asset);
        expect(file.existsSync(), isTrue, reason: '$asset no existe');
        final bytes = file.readAsBytesSync();
        expect(
          String.fromCharCodes(bytes.take(4)),
          'glTF',
          reason: '$asset no es un GLB',
        );
        expect(
          bytes.length,
          lessThan(200 * 1024),
          reason: '$asset es demasiado pesado',
        );
        expect(
          pubspec,
          contains(asset),
          reason: '$asset no está en pubspec.yaml',
        );
      }
    },
  );

  test('hay dos modelos de piloto repartidos entre los 12', () {
    expect(drivers.map((d) => d.modelAsset).toSet(), hasLength(2));
  });
}
