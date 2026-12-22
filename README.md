# Fórmula Uno: telemetría y tiempos de vuelta, offline-first

Juego didáctico de tiempos de carrera estilo F1 (pilotos, equipos y circuitos **ficticios**).

- `backend/`: API en Rust (axum + sqlx + PostgreSQL) con **3 capas**.
- `mobile/`: app Flutter **offline-first**: registra vueltas sin conexión (SQLite) y las sincroniza después.
- `docker-compose.yml`: API + PostgreSQL.
- `tools/blender/make_assets.py`: genera los modelos 3D low-poly (circuitos y pilotos).
- `.github/workflows/ci.yml`: integración continua (backend, app y build de Docker).

## Estructura

```
fUno/
├── Cargo.toml                  workspace (miembro: backend)
├── docker-compose.yml
├── .github/workflows/ci.yml           fmt, clippy, tests (con y sin PostgreSQL), analyze, build
├── tools/blender/make_assets.py       script que genera los .glb
├── backend/
│   ├── Dockerfile
│   ├── migrations/0001_init.sql        esquema + catálogo (12 pilotos, 3 circuitos)
│   └── src/
│       ├── main.rs                     único lugar que conecta las capas
│       ├── business/                   reglas (sin axum ni sqlx)
│       │   ├── model.rs  error.rs  ranking.rs  service.rs
│       │   ├── repository.rs           trait RaceRepository (puerto)
│       │   └── memory.rs               repositorio en memoria (pruebas)
│       ├── persistence/pg.rs           PgRaceRepository (PostgreSQL)
│       └── presentation/               rutas, DTOs y errores HTTP
│   └── tests/concurrency.rs            envíos simultáneos contra PostgreSQL real
└── mobile/
    ├── assets/models/                  car.glb, track_*.glb (3 circuitos), driver_a/b.glb
    ├── assets/images/car_fallback.png  imagen si el modelo no carga
    ├── lib/
    │   ├── data/       local_db.dart (SQL), api_client.dart (HTTP), catalog.dart
    │   ├── domain/     modelos
    │   ├── logic/      sync_service, standings, lap_simulator, app_controller
    │   └── ui/         pantallas (no ejecutan SQL ni HTTP)
    └── test/
```

## Arquitectura

### Vista general

```mermaid
flowchart LR
    subgraph Movil["Celular (Flutter)"]
        UI["Pantallas<br/>Carrera y Clasificación"]
        SQ[("SQLite local<br/>pending / synced / rejected")]
        SY["Servicio de sincronización"]
        UI -->|"guarda y lee siempre"| SQ
        SY <-->|"lee pendientes, marca resultado"| SQ
    end
    subgraph Servidor["Servidor (Docker Compose)"]
        API["API en Rust<br/>axum"]
        PG[("PostgreSQL")]
        API -->|"sqlx"| PG
    end
    SY <-->|"HTTP + JSON"| API
```

### Las 3 capas del backend

```mermaid
flowchart TB
    M["main.rs<br/>único lugar que conecta las capas"]
    P["presentation<br/>rutas HTTP, JSON, códigos de estado"]
    B["business<br/>reglas + trait RaceRepository"]
    D["persistence<br/>PgRaceRepository (sqlx)"]
    DB[("PostgreSQL")]
    M -.-> P
    M -.-> D
    P -->|"usa"| B
    D -->|"implementa el trait"| B
    D --> DB
```

La flecha de `persistence` apunta hacia `business`: la lógica define lo que necesita y la base de
datos se adapta a eso. Por eso las reglas se prueban con un repositorio en memoria, sin PostgreSQL.

- **business** define el trait `RaceRepository` (lo que necesita) y las reglas: `lap_ms > 40000`
  (`MIN_LAP_MS`), idempotencia por `id`, existencia de piloto y circuito, mejor vuelta por piloto,
  desempate (`recorded_at` más antiguo y luego `id`) y puntos 25-18-15-12-10-8-6-4-2-1. No importa
  `axum` ni `sqlx`.
- **persistence** implementa el trait con `sqlx::query` (sin macros `query!`, compila sin base de datos).
  La inserción es `INSERT … ON CONFLICT (id) DO NOTHING`: dos envíos simultáneos no pueden duplicar.
- **presentation** solo traduce HTTP ⇄ dominio y elige códigos de estado.

### Ciclo de vida de una vuelta en el celular

```mermaid
stateDiagram-v2
    [*] --> pending: la app la guarda al terminar (con o sin red)
    pending --> synced: el servidor responde accepted o duplicate
    pending --> rejected: el servidor responde rejected (con el motivo)
    pending --> pending: sin conexión, se reintenta después
    synced --> [*]
    rejected --> [*]
```

### Secuencia (Borde, Control, Entidad): guardar sin internet y sincronizar después

Cada participante lleva su estereotipo. Reglas que respeta el diagrama: el usuario solo habla con
bordes; los bordes solo llaman a controles; los controles llaman a otros controles, a entidades y al
borde del sistema externo (`HttpRaceApi`); ninguna entidad inicia llamadas.

| Estereotipo | App (Flutter) | Servidor (Rust) |
|---|---|---|
| **Borde** | `RacePage`, `LeaderboardPage`, `HttpRaceApi` | `handlers` (`sync_batch`, `leaderboard`) |
| **Control** | `AppController`, `SyncService` | `RaceService` |
| **Entidad** | `Lap` y clasificación, guardadas por `LocalDb` (SQLite) | `Lap`, guardada por `RaceRepository` (PostgreSQL) |

**1. Guardar una vuelta sin conexión**

```mermaid
sequenceDiagram
    actor U as Usuario
    participant RP as «boundary»<br/>RacePage
    participant AC as «control»<br/>AppController
    participant LD as «entity»<br/>Lap en LocalDb (SQLite)

    U->>RP: Iniciar vuelta
    RP->>AC: recordLap(lapMs)
    AC->>LD: insertLap (id UUID, estado pending)
    AC->>LD: lee clasificación y vueltas (reload)
    LD-->>AC: filas del servidor + vueltas locales
    AC-->>RP: estado actualizado (la vuelta aparece como provisional)
    RP-->>U: muestra la vuelta guardada
```

**2. Sincronizar**

```mermaid
sequenceDiagram
    actor U as Usuario
    participant LP as «boundary»<br/>LeaderboardPage
    participant AC as «control»<br/>AppController
    participant SS as «control»<br/>SyncService
    participant LD as «entity»<br/>Lap en LocalDb (SQLite)
    participant HC as «boundary»<br/>HttpRaceApi (cliente)
    participant H as «boundary»<br/>handlers (axum)
    participant RS as «control»<br/>RaceService
    participant E as «entity»<br/>Lap en PostgreSQL (RaceRepository)

    U->>LP: pulsa Sincronizar
    LP->>AC: sync()
    AC->>SS: sync()
    SS->>LD: pendingLaps(limit 500)
    LD-->>SS: vueltas pending
    SS->>HC: postBatch(vueltas)

    alt sin conexión
        HC--xSS: NetworkFailure
        SS-->>AC: SyncException(offline)
        AC-->>LP: mensaje de error, las vueltas siguen pending
    else con conexión
        HC->>H: POST /sync/batch
        H->>RS: submit_batch(vueltas)
        RS->>RS: valida cada vuelta (más de 40 s, piloto y circuito existen)
        RS->>E: insert ON CONFLICT (id) DO NOTHING
        E-->>RS: creada o duplicada
        RS-->>H: un resultado por vuelta
        H-->>HC: accepted, duplicate o rejected
        HC-->>SS: BatchResult por vuelta
        SS->>LD: applyBatchResults (synced o rejected)
        SS->>HC: fetchLeaderboard(updated_after)
        HC->>H: GET /leaderboard
        H->>RS: leaderboard(track_id, updated_after)
        RS->>E: lee vueltas del circuito
        E-->>RS: vueltas
        RS->>RS: rank (mejor vuelta, desempate, puntos)
        RS-->>H: changed, entries, server_time
        H-->>HC: respuesta JSON
        HC-->>SS: LeaderboardResponse
        SS->>LD: saveLeaderboard + server_time (una transacción)
        SS-->>AC: SyncReport
        AC->>LD: lee clasificación y pendientes (reload)
        AC-->>LP: notifyListeners, pantalla actualizada
    end
    LP-->>U: muestra el resultado
```

Si la conexión se corta justo después de enviar, la app no sabe si el servidor recibió el lote. Puede
reenviarlo sin riesgo: el `id` de cada vuelta es único, así que la segunda vez responde `duplicate`.

## Arrancar el backend

```bash
docker compose up --build          # API en http://localhost:8080
# Si el 8080 de tu equipo está ocupado:  API_PORT=18080 docker compose up --build
docker compose down -v             # parar y borrar datos
```

Sin Docker: `DATABASE_URL=postgres://usuario:clave@localhost/f1 cargo run -p f1-backend`
(aplica las migraciones al arrancar; `BIND_ADDR` por defecto `0.0.0.0:8080`).

## Pruebas

```bash
cargo test                                   # sin PostgreSQL
cargo clippy --all-targets -- -D warnings

# Concurrencia contra PostgreSQL real (usa una base APARTE, no la de desarrollo):
DB_PORT=15432 docker compose up -d
docker compose exec db psql -U f1 -d f1 -c "CREATE DATABASE f1_test"
TEST_DATABASE_URL=postgres://f1:f1@127.0.0.1:15432/f1_test \
  cargo test -p f1-backend --test concurrency -- --ignored

cd mobile
flutter pub get
flutter analyze
flutter test                                 # sin servidor
# Extremo a extremo contra un backend real levantado:
flutter test test/e2e_backend_test.dart --dart-define=E2E_API_URL=http://localhost:8080
```

## Usar la app

```bash
cd mobile
flutter run --dart-define=API_URL=http://10.0.2.2:8080
```

| Dónde corre la app | `API_URL` |
|---|---|
| Emulador de Android (por defecto) | `http://10.0.2.2:8080` |
| Simulador de iOS | `http://localhost:8080` |
| Teléfono físico por Wi-Fi | `http://<IP-de-tu-PC>:8080` (misma red; abre el puerto en el firewall) |
| Teléfono físico por cable USB | `adb reverse tcp:8080 tcp:<puerto-de-la-API>` y `http://localhost:8080` |

Con `adb reverse` el tráfico viaja por el cable, no por la red del teléfono: el modo avión **no** lo corta. Para simular «servidor inalcanzable» en un teléfono real hay que quitar el túnel (`adb reverse --remove-all`) y apagar el Wi-Fi.

HTTP sin cifrar solo está permitido en desarrollo: en Android, el `network_security_config.xml` de
`src/debug` permite HTTP, y el de `src/main` (release) solo permite `localhost` (lo usa el visor 3D);
en iOS, `NSAllowsLocalNetworking` solo cubre la red local. En producción usa HTTPS.

Uso: elige piloto y circuito → **Iniciar / Registrar vuelta** (≈8 s, el cronómetro corre acelerado y
al terminar guarda un tiempo aleatorio de 60 000–95 000 ms) → pestaña **Clasificación** → **Sincronizar**.
En modo avión puedes registrar vueltas: quedan `pending` y aparecen en la clasificación como *provisional*.
Con la app abierta, al volver la conexión (de «sin red» a «con red») sincroniza sola si hay vueltas pendientes; no hay sincronización en segundo plano.
El escenario muestra el monoplaza y, en las esquinas, el piloto y la maqueta del circuito elegidos.

## API (ejemplos `curl`)

```bash
H='content-type: application/json'
LAP='{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","driver_id":"drv-01","track_id":"trk-costa","lap_ms":70000,"recorded_at":"2026-01-01T12:00:00Z"}'

# 201 la primera vez · 200 si se reenvía idéntica · 409 mismo id con otros datos · 422 regla incumplida
curl -i -X POST localhost:8080/laps -H "$H" -d "$LAP"

# Lote de 1 a 500 vueltas: 200 con un resultado por vuelta
curl -X POST localhost:8080/sync/batch -H "$H" -d "{\"laps\":[$LAP]}"
# {"results":[{"id":"…","status":"accepted"|"duplicate"|"rejected","reason":"lap_too_fast"}]}

# Clasificación completa (track_id obligatorio)
curl "localhost:8080/leaderboard?track_id=trk-costa"
# Solo si hay vueltas recibidas después de updated_after; si no, "changed": false y entries vacío
curl "localhost:8080/leaderboard?track_id=trk-costa&updated_after=2026-01-01T12:00:00Z"
```

Errores: `{ "error": { "code": "lap_too_fast", "message": "…" } }`. Códigos: `lap_too_fast`,
`unknown_driver`, `unknown_track`, `id_conflict`, `invalid_batch_size`, `track_not_found`,
`missing_track_id`, `invalid_updated_after`, `invalid_payload`, `invalid_json`, `internal_error`.
Catálogo: `drv-01`…`drv-12`; circuitos `trk-costa`, `trk-montana`, `trk-desierto`.

## Decisiones no definidas en el enunciado

- **Raíz del proyecto:** el `cargo new` estaba en `fUno/` (el repositorio git), no en la carpeta superior; ahí viven el workspace, `backend/`, `mobile/` y `docker-compose.yml`.
- **Precisión de `recorded_at`:** el negocio la trunca a microsegundos (lo que guarda PostgreSQL). Sin esto, reenviar una vuelta con nanosegundos se vería como «datos distintos» (409).
- **Lotes:** el cuerpo es `{"laps":[…]}`. Un elemento roto (UUID mal formado, campo ausente) se rechaza con `invalid_payload` sin cancelar el resto. Un fallo de base de datos sí aborta el lote (500); reenviarlo es seguro por la idempotencia.
- **Circuito inexistente en `/leaderboard`:** 404 `track_not_found`. En `/laps` es 422 `unknown_track`.
- **Clasificación local:** las filas del servidor cuentan como más antiguas que cualquier vuelta local (gana el servidor en empates). Las vueltas `synced` cuentan aunque la tabla descargada aún no las refleje; solo las `pending` se marcan provisionales; las `rejected` no cuentan.
- **«Sin cambios»:** se conservan las filas guardadas y solo avanza el `server_time`.
- **Fallo a mitad de sincronización:** los lotes ya confirmados se aplican al terminar cada uno; si falla la descarga de clasificaciones, esas vueltas ya quedaron `synced`.
- **Modelos 3D:** `car.glb` (~700 triángulos), 3 circuitos (~1100 triángulos cada uno) y 2 pilotos (~260) compartidos entre los 12 (alternados por orden). Se generan con `tools/blender/make_assets.py` (`blender --background --python tools/blender/make_assets.py -- mobile/assets/models`) y están incluidos en la app. `model_viewer_plus` sirve el JavaScript del visor desde sus propios assets, sin internet. Si el archivo falta, se muestra `car_fallback.png`.
- **Puertos:** `API_PORT` publica la API en otro puerto del host (por defecto 8080); `DB_PORT` publica PostgreSQL solo en `127.0.0.1` (por defecto 5432) para las pruebas de concurrencia.
- **Sincronización automática:** solo al pasar de sin red a con red y con la app abierta, tras 2 s de espera. Que haya red no garantiza que el servidor responda: si falla, se muestra el mensaje y se puede reintentar a mano.
