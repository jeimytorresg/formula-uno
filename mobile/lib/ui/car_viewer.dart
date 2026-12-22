import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

import '../data/catalog.dart';

const String carModelAsset = 'assets/models/car.glb';
const String carFallbackAsset = 'assets/images/car_fallback.png';

/// Visor 3D genérico. Los modelos van dentro de la app, así que funciona en
/// modo avión. Si el archivo falta o no se puede leer, se muestra `fallback` y
/// el resto de la app sigue funcionando.
class ModelView extends StatefulWidget {
  const ModelView({
    super.key,
    required this.src,
    required this.fallback,
    this.alt = 'Modelo 3D',
    this.interactive = true,
    this.cameraOrbit,
    this.cameraTarget,
    this.fieldOfView,
    this.autoRotate = true,
    this.overlay,
  });

  final String src;
  final Widget fallback;
  final String alt;

  /// Si es `false` solo gira sola (útil para miniaturas).
  final bool interactive;

  /// Posición de la cámara (`theta phi radio`); un radio mayor aleja el modelo.
  final String? cameraOrbit;

  /// Punto al que mira la cámara (`x y z`, con unidades).
  final String? cameraTarget;

  /// Campo de visión vertical (por ejemplo `30deg`).
  final String? fieldOfView;

  /// Si el modelo gira solo. Con `false` y `interactive: false` la cámara queda fija.
  final bool autoRotate;

  /// Se dibuja encima del modelo, sin recibir toques, solo cuando el modelo carga.
  final Widget? overlay;

  @override
  State<ModelView> createState() => _ModelViewState();
}

class _ModelViewState extends State<ModelView> {
  late Future<bool> _available = _check(widget.src);

  static Future<bool> _check(String asset) async {
    try {
      final data = await rootBundle.load(asset);
      return data.lengthInBytes > 0;
    } catch (_) {
      return false;
    }
  }

  @override
  void didUpdateWidget(ModelView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.src != widget.src) _available = _check(widget.src);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _available,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data != true) return widget.fallback;
        final viewer = ModelViewer(
          // Con otra `src` hay que recrear el WebView para que cargue el modelo.
          key: ValueKey(widget.src),
          src: widget.src,
          alt: widget.alt,
          autoRotate: widget.autoRotate,
          cameraControls: widget.interactive,
          cameraOrbit: widget.cameraOrbit,
          cameraTarget: widget.cameraTarget,
          fieldOfView: widget.fieldOfView,
          disableZoom: true,
          disablePan: !widget.interactive,
          disableTap: !widget.interactive,
          interactionPrompt: InteractionPrompt.none,
          backgroundColor: const Color(0xFF14161A),
        );
        final overlay = widget.overlay;
        if (overlay == null) return viewer;
        return Stack(
          children: [
            viewer,
            Positioned.fill(child: IgnorePointer(child: overlay)),
          ],
        );
      },
    );
  }
}

/// Monoplaza grande, con imagen fija de respaldo.
class CarViewer extends StatelessWidget {
  const CarViewer({super.key});

  @override
  Widget build(BuildContext context) {
    return const ModelView(
      src: carModelAsset,
      alt: 'Monoplaza de Fórmula Uno en 3D',
      // Algo más lejos que el valor por defecto: así cabe bajo las tarjetas.
      cameraOrbit: '0deg 75deg 135%',
      fallback: _FallbackImage(),
    );
  }
}

/// Escenario de la pantalla de carrera: el monoplaza en grande y, en las
/// esquinas, la maqueta del circuito elegido y el piloto elegido.
class RaceStage extends StatelessWidget {
  const RaceStage({super.key, required this.trackId, required this.driverId});

  final String trackId;
  final String driverId;

  @override
  Widget build(BuildContext context) {
    final track = trackById(trackId);
    final driver = driverById(driverId);
    return Stack(
      children: [
        // Un solo fondo para todo el escenario (el visor del carro empieza más abajo).
        const Positioned.fill(child: ColoredBox(color: Color(0xFF14161A))),
        // El carro ocupa la parte baja; las tarjetas quedan arriba, sin taparlo.
        const Positioned(
          top: 52,
          left: 0,
          right: 0,
          bottom: 0,
          child: CarViewer(),
        ),
        Positioned(
          top: 6,
          left: 6,
          child: _Corner(
            key: const Key('corner-driver'),
            asset: driver.modelAsset,
            label: driver.name,
            icon: Icons.person,
          ),
        ),
        Positioned(
          top: 6,
          right: 6,
          child: _Corner(
            key: const Key('corner-track'),
            asset: track.modelAsset,
            label: track.name,
            icon: Icons.route,
          ),
        ),
      ],
    );
  }
}

class _Corner extends StatelessWidget {
  const _Corner({
    super.key,
    required this.asset,
    required this.label,
    required this.icon,
  });

  final String asset;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 104,
      decoration: BoxDecoration(
        color: const Color(0xFF14161A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(
            child: ModelView(
              src: asset,
              alt: label,
              interactive: false,
              fallback: Center(child: Icon(icon, size: 36)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}

class _FallbackImage extends StatelessWidget {
  const _FallbackImage();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      carFallbackAsset,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) =>
          const Center(child: Icon(Icons.sports_score, size: 72)),
    );
  }
}
