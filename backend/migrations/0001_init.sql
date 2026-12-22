-- Catálogo fijo y ficticio. Los identificadores son los mismos que usa la app
-- móvil en sus datos iniciales (mobile/lib/data/catalog.dart).
CREATE TABLE drivers (
    id   TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    team TEXT NOT NULL
);

CREATE TABLE tracks (
    id   TEXT PRIMARY KEY,
    name TEXT NOT NULL
);

CREATE TABLE laps (
    id          UUID        PRIMARY KEY,
    driver_id   TEXT        NOT NULL REFERENCES drivers (id),
    track_id    TEXT        NOT NULL REFERENCES tracks (id),
    lap_ms      BIGINT      NOT NULL CHECK (lap_ms > 40000),
    recorded_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL
);

-- Soporta tanto "¿hay algo nuevo?" como la lectura de un circuito.
CREATE INDEX laps_track_received_idx ON laps (track_id, received_at);

INSERT INTO drivers (id, name, team) VALUES
    ('drv-01', 'Lucas Valverde',   'Aurora Racing'),
    ('drv-02', 'Mara Quintero',    'Aurora Racing'),
    ('drv-03', 'Tomás Ibarra',     'Vortex GP'),
    ('drv-04', 'Nadia Corvalán',   'Vortex GP'),
    ('drv-05', 'Hugo Ferrand',     'Nimbus Motorsport'),
    ('drv-06', 'Elena Sorrentino', 'Nimbus Motorsport'),
    ('drv-07', 'Bruno Yamada',     'Pampa Speed'),
    ('drv-08', 'Inés Larrazábal',  'Pampa Speed'),
    ('drv-09', 'Karim Delacroix',  'Cóndor Engineering'),
    ('drv-10', 'Sofía Brandt',     'Cóndor Engineering'),
    ('drv-11', 'Mateo Okonkwo',    'Meridian Works'),
    ('drv-12', 'Valeria Östberg',  'Meridian Works');

INSERT INTO tracks (id, name) VALUES
    ('trk-costa',    'Gran Premio de la Costa'),
    ('trk-montana',  'Circuito de la Montaña'),
    ('trk-desierto', 'Autódromo del Desierto');
