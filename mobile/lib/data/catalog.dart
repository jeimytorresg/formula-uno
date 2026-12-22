/// Catálogo inicial. Los identificadores son los mismos que siembra la
/// migración del backend (backend/migrations/0001_init.sql): si uno cambia,
/// hay que cambiar el otro.
class Driver {
  const Driver(this.id, this.name, this.team, this.modelAsset);
  final String id;
  final String name;
  final String team;

  /// Modelo 3D (.glb) del piloto. Hay dos modelos compartidos entre los 12.
  final String modelAsset;
}

class Track {
  const Track(
    this.id,
    this.name,
    this.modelAsset, {
    required this.phase,
    required this.stretch,
  });
  final String id;
  final String name;

  /// Forma del trazado: los mismos parámetros que usa `tools/blender/make_assets.py`
  /// para generar la maqueta 3D, así el mapa 2D coincide con ella.
  final double phase;
  final double stretch;

  /// Maqueta 3D (.glb) del circuito.
  final String modelAsset;
}

const String _driverA = 'assets/models/driver_a.glb';
const String _driverB = 'assets/models/driver_b.glb';

const List<Driver> drivers = [
  Driver('drv-01', 'Lucas Valverde', 'Aurora Racing', _driverA),
  Driver('drv-02', 'Mara Quintero', 'Aurora Racing', _driverB),
  Driver('drv-03', 'Tomás Ibarra', 'Vortex GP', _driverA),
  Driver('drv-04', 'Nadia Corvalán', 'Vortex GP', _driverB),
  Driver('drv-05', 'Hugo Ferrand', 'Nimbus Motorsport', _driverA),
  Driver('drv-06', 'Elena Sorrentino', 'Nimbus Motorsport', _driverB),
  Driver('drv-07', 'Bruno Yamada', 'Pampa Speed', _driverA),
  Driver('drv-08', 'Inés Larrazábal', 'Pampa Speed', _driverB),
  Driver('drv-09', 'Karim Delacroix', 'Cóndor Engineering', _driverA),
  Driver('drv-10', 'Sofía Brandt', 'Cóndor Engineering', _driverB),
  Driver('drv-11', 'Mateo Okonkwo', 'Meridian Works', _driverA),
  Driver('drv-12', 'Valeria Östberg', 'Meridian Works', _driverB),
];

const List<Track> tracks = [
  Track(
    'trk-costa',
    'Gran Premio de la Costa',
    'assets/models/track_costa.glb',
    phase: 0.4,
    stretch: 0.85,
  ),
  Track(
    'trk-montana',
    'Circuito de la Montaña',
    'assets/models/track_montana.glb',
    phase: 1.7,
    stretch: 0.9,
  ),
  Track(
    'trk-desierto',
    'Autódromo del Desierto',
    'assets/models/track_desierto.glb',
    phase: 3.1,
    stretch: 1.0,
  ),
];

String driverName(String id) => drivers
    .firstWhere((d) => d.id == id, orElse: () => Driver(id, id, '', _driverA))
    .name;

Driver driverById(String id) => drivers.firstWhere((d) => d.id == id);

Track trackById(String id) => tracks.firstWhere((t) => t.id == id);
