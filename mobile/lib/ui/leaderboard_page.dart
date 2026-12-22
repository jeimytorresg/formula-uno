import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../logic/app_controller.dart';
import '../logic/format.dart';

class LeaderboardPage extends StatelessWidget {
  const LeaderboardPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final lastSync = controller.lastSync?.toLocal();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String>(
              initialValue: controller.trackId,
              decoration: const InputDecoration(labelText: 'Circuito'),
              items: [
                for (final t in tracks)
                  DropdownMenuItem(value: t.id, child: Text(t.name)),
              ],
              onChanged: (v) => controller.selectTrack(v!),
            ),
            const SizedBox(height: 12),
            Text(
              lastSync == null
                  ? 'Última sincronización: nunca'
                  : 'Última sincronización: ${_formatDate(lastSync)}',
              key: const Key('last-sync'),
            ),
            Text(
              'Vueltas pendientes: ${controller.pendingCount}',
              key: const Key('pending-count'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('sync-button'),
              onPressed: controller.syncing ? null : controller.sync,
              icon: controller.syncing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
              label: Text(
                controller.syncing ? 'Sincronizando…' : 'Sincronizar',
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
            const Divider(height: 32),
            if (controller.standings.isEmpty)
              const Text('Aún no hay tiempos en este circuito.'),
            for (final row in controller.standings)
              ListTile(
                key: Key('row-${row.driverId}'),
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Text('${row.position}')),
                title: Text(driverName(row.driverId)),
                subtitle: Text(
                  row.provisional
                      ? '${formatLapTime(row.bestLapMs)} · provisional (sin sincronizar)'
                      : formatLapTime(row.bestLapMs),
                  style: row.provisional
                      ? const TextStyle(fontStyle: FontStyle.italic)
                      : null,
                ),
                trailing: Text('${row.points} pts'),
              ),
          ],
        );
      },
    );
  }

  static String _formatDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
