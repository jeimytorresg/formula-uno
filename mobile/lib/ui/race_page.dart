import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../domain/models.dart';
import '../logic/app_controller.dart';
import '../logic/format.dart';
import '../logic/lap_simulator.dart';
import 'track_run_view.dart';

/// Construye el escenario 3D para el circuito y el piloto elegidos.
typedef StageBuilder = Widget Function(
  BuildContext context,
  String trackId,
  String driverId,
);

class RacePage extends StatefulWidget {
  const RacePage({
    super.key,
    required this.controller,
    required this.stageBuilder,
    this.simulator,
  });

  final AppController controller;
  final StageBuilder stageBuilder;
  final LapSimulator? simulator;

  @override
  State<RacePage> createState() => _RacePageState();
}

class _RacePageState extends State<RacePage> {
  late final LapSimulator _simulator = widget.simulator ?? LapSimulator();

  @override
  void dispose() {
    _simulator.dispose();
    super.dispose();
  }

  Future<void> _startLap() async {
    final lapMs = await _simulator.start();
    if (lapMs == null) return;
    await widget.controller.recordLap(lapMs);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([controller, _simulator]),
      builder: (context, _) {
        final running = _simulator.running;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String>(
              key: const Key('driver-select'),
              initialValue: controller.driverId,
              decoration: const InputDecoration(labelText: 'Piloto'),
              items: [
                for (final d in drivers)
                  DropdownMenuItem(
                    value: d.id,
                    child: Text('${d.name} · ${d.team}'),
                  ),
              ],
              onChanged: running ? null : (v) => controller.selectDriver(v!),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('track-select'),
              initialValue: controller.trackId,
              decoration: const InputDecoration(labelText: 'Circuito'),
              items: [
                for (final t in tracks)
                  DropdownMenuItem(value: t.id, child: Text(t.name)),
              ],
              onChanged: running ? null : (v) => controller.selectTrack(v!),
            ),
            const SizedBox(height: 12),
            // Al correr, la pista pasa a primer plano y el auto es un punto rojo.
            AnimatedContainer(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeInOut,
              height: running ? 380 : 260,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: running
                    ? TrackRunView(
                        key: const Key('track-run'),
                        track: trackById(controller.trackId),
                        progress: _simulator.progress,
                      )
                    : KeyedSubtree(
                        key: const Key('stage'),
                        child: widget.stageBuilder(
                          context,
                          controller.trackId,
                          controller.driverId,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                formatLapTime(_simulator.displayMs),
                key: const Key('stopwatch'),
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            LinearProgressIndicator(value: running ? _simulator.progress : 0),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('start-lap'),
              onPressed: running ? null : _startLap,
              icon: Icon(running ? Icons.timer : Icons.play_arrow),
              label: Text(
                running ? 'Corriendo…' : 'Iniciar / Registrar vuelta',
              ),
            ),
            if (controller.message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  controller.message!,
                  style: TextStyle(
                    color: controller.messageIsError
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              'Últimas vueltas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final lap in controller.recentLaps) _LapTile(lap: lap),
          ],
        );
      },
    );
  }
}

class _LapTile extends StatelessWidget {
  const _LapTile({required this.lap});
  final Lap lap;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (lap.syncStatus) {
      SyncStatus.pending => ('pendiente', Icons.schedule),
      SyncStatus.synced => ('sincronizada', Icons.cloud_done),
      SyncStatus.rejected => (
        'rechazada: ${lap.rejectReason}',
        Icons.error_outline,
      ),
    };
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text('${formatLapTime(lap.lapMs)} · ${driverName(lap.driverId)}'),
      subtitle: Text(label),
    );
  }
}
