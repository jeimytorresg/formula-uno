import 'package:material_ui/material_ui.dart';

import '../logic/app_controller.dart';
import 'car_viewer.dart';
import 'leaderboard_page.dart';
import 'race_page.dart';

class F1App extends StatelessWidget {
  const F1App({
    super.key,
    required this.controller,
    this.stageBuilder = _defaultStage,
  });

  final AppController controller;

  /// Permite sustituir el escenario 3D (los tests no tienen WebView).
  final StageBuilder stageBuilder;

  static Widget _defaultStage(
    BuildContext context,
    String trackId,
    String driverId,
  ) => RaceStage(trackId: trackId, driverId: driverId);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fórmula Uno',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFD50000),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: HomePage(controller: controller, stageBuilder: stageBuilder),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.controller,
    required this.stageBuilder,
  });

  final AppController controller;
  final StageBuilder stageBuilder;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        // IndexedStack mantiene viva la carrera aunque se cambie de pestaña.
        child: IndexedStack(
          index: _index,
          children: [
            RacePage(
              controller: widget.controller,
              stageBuilder: widget.stageBuilder,
            ),
            LeaderboardPage(controller: widget.controller),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.flag), label: 'Carrera'),
          NavigationDestination(
            icon: Icon(Icons.leaderboard),
            label: 'Clasificación',
          ),
        ],
      ),
    );
  }
}
