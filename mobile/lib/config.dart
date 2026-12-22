/// URL del backend. Se cambia al compilar: `--dart-define=API_URL=http://...`.
/// El valor por defecto es el alias del host dentro del emulador de Android.
const String apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8080',
);
