//! Pruebas HTTP de extremo a extremo de la capa, con repositorio en memoria.

use std::sync::Arc;

use axum::Router;
use axum::body::Body;
use axum::http::{Request, StatusCode, header};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use tower::ServiceExt;

use super::router;
use crate::business::memory::InMemoryRepository;
use crate::business::service::RaceService;

fn app() -> Router {
    router(Arc::new(RaceService::new(
        InMemoryRepository::with_default_catalog(),
    )))
}

async fn call(app: &Router, method: &str, uri: &str, body: Option<Value>) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    let request = match body {
        Some(json) => {
            builder = builder.header(header::CONTENT_TYPE, "application/json");
            builder.body(Body::from(json.to_string())).unwrap()
        }
        None => builder.body(Body::empty()).unwrap(),
    };
    let response = app.clone().oneshot(request).await.unwrap();
    let status = response.status();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let value = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    (status, value)
}

fn lap(id: &str, lap_ms: i64) -> Value {
    json!({
        "id": id, "driver_id": "drv-01", "track_id": "trk-costa",
        "lap_ms": lap_ms, "recorded_at": "2026-01-01T12:00:00Z"
    })
}

const ID_A: &str = "11111111-1111-4111-8111-111111111111";
const ID_B: &str = "22222222-2222-4222-8222-222222222222";

#[tokio::test]
async fn post_lap_returns_201_then_200_then_409_then_422() {
    let app = app();

    let (status, body) = call(&app, "POST", "/laps", Some(lap(ID_A, 70_000))).await;
    assert_eq!(
        (status, body["status"].as_str()),
        (StatusCode::CREATED, Some("accepted"))
    );

    let (status, body) = call(&app, "POST", "/laps", Some(lap(ID_A, 70_000))).await;
    assert_eq!(
        (status, body["status"].as_str()),
        (StatusCode::OK, Some("duplicate"))
    );

    let (status, body) = call(&app, "POST", "/laps", Some(lap(ID_A, 65_000))).await;
    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(body["error"]["code"], "id_conflict");

    let (status, body) = call(&app, "POST", "/laps", Some(lap(ID_B, 40_000))).await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["error"]["code"], "lap_too_fast");
}

#[tokio::test]
async fn malformed_body_uses_the_error_format() {
    let app = app();
    let (status, body) = call(&app, "POST", "/laps", Some(json!({ "id": "x" }))).await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["error"]["code"], "invalid_payload");
}

#[tokio::test]
async fn batch_returns_200_with_one_result_per_lap() {
    let app = app();
    call(&app, "POST", "/laps", Some(lap(ID_A, 70_000))).await;

    let batch = json!({ "laps": [
        lap(ID_B, 71_000),
        lap(ID_A, 70_000),
        lap("33333333-3333-4333-8333-333333333333", 1_000),
        { "id": "broken" }
    ]});
    let (status, body) = call(&app, "POST", "/sync/batch", Some(batch)).await;

    assert_eq!(status, StatusCode::OK);
    let statuses: Vec<_> = body["results"]
        .as_array()
        .unwrap()
        .iter()
        .map(|r| (r["status"].as_str().unwrap(), r["reason"].as_str()))
        .collect();
    assert_eq!(
        statuses,
        vec![
            ("accepted", None),
            ("duplicate", None),
            ("rejected", Some("lap_too_fast")),
            ("rejected", Some("invalid_payload")),
        ]
    );
}

#[tokio::test]
async fn empty_batch_is_rejected() {
    let app = app();
    let (status, body) = call(&app, "POST", "/sync/batch", Some(json!({ "laps": [] }))).await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["error"]["code"], "invalid_batch_size");
}

#[tokio::test]
async fn leaderboard_requires_track_id_and_validates_updated_after() {
    let app = app();
    let (status, body) = call(&app, "GET", "/leaderboard", None).await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["error"]["code"], "missing_track_id");

    let (status, body) = call(
        &app,
        "GET",
        "/leaderboard?track_id=trk-costa&updated_after=ayer",
        None,
    )
    .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["error"]["code"], "invalid_updated_after");

    let (status, body) = call(&app, "GET", "/leaderboard?track_id=trk-luna", None).await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert_eq!(body["error"]["code"], "track_not_found");
}

#[tokio::test]
async fn leaderboard_returns_ranking_and_then_no_change() {
    let app = app();
    call(&app, "POST", "/laps", Some(lap(ID_A, 70_000))).await;

    let (status, body) = call(&app, "GET", "/leaderboard?track_id=trk-costa", None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["changed"], true);
    assert_eq!(body["entries"][0]["driver_id"], "drv-01");
    assert_eq!(body["entries"][0]["points"], 25);

    let (_, body) = call(
        &app,
        "GET",
        "/leaderboard?track_id=trk-costa&updated_after=2999-01-01T00:00:00Z",
        None,
    )
    .await;
    assert_eq!(body["changed"], false);
    assert_eq!(body["entries"].as_array().unwrap().len(), 0);
}

#[tokio::test]
async fn unknown_route_uses_the_error_format() {
    let app = app();
    let (status, body) = call(&app, "GET", "/nada", None).await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert_eq!(body["error"]["code"], "not_found");
}
