import 'package:flutter/widgets.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'config.dart';
import 'data/api_client.dart';
import 'data/catalog.dart';
import 'data/local_db.dart';
import 'logic/app_controller.dart';
import 'logic/sync_service.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = await LocalDb.open(p.join(await getDatabasesPath(), 'f1.db'));
  final sync = SyncService(
    db: db,
    api: HttpRaceApi(apiUrl, http.Client()),
    trackIds: [for (final t in tracks) t.id],
  );
  final controller = AppController(db: db, sync: sync);
  await controller.load();

  // Sincroniza sola al recuperar la red (solo con la app abierta).
  bool isOnline(List<ConnectivityResult> r) =>
      r.any((c) => c != ConnectivityResult.none);
  final connectivity = Connectivity();
  controller.watchConnectivity(
    connectivity.onConnectivityChanged.map(isOnline),
    initiallyOnline: isOnline(await connectivity.checkConnectivity()),
  );

  runApp(F1App(controller: controller));
}
