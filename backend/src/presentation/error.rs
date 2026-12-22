//! Traduce errores del dominio y de extracción a respuestas HTTP uniformes:
//! `{ "error": { "code": "...", "message": "..." } }`.

use axum::Json;
use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use serde_json::json;

use crate::business::error::DomainError;

#[derive(Debug)]
pub struct ApiError {
    pub status: StatusCode,
    pub code: &'static str,
    pub message: String,
}

impl ApiError {
    pub fn new(status: StatusCode, code: &'static str, message: impl Into<String>) -> Self {
        Self {
            status,
            code,
            message: message.into(),
        }
    }

    pub fn unprocessable(code: &'static str, message: impl Into<String>) -> Self {
        Self::new(StatusCode::UNPROCESSABLE_ENTITY, code, message)
    }
}

impl From<DomainError> for ApiError {
    fn from(error: DomainError) -> Self {
        let status = match &error {
            DomainError::LapTooFast
            | DomainError::UnknownDriver
            | DomainError::UnknownTrack
            | DomainError::InvalidBatchSize => StatusCode::UNPROCESSABLE_ENTITY,
            DomainError::IdConflict => StatusCode::CONFLICT,
            DomainError::TrackNotFound => StatusCode::NOT_FOUND,
            DomainError::Repository(inner) => {
                // El detalle técnico se queda en el log; el cliente no lo necesita.
                tracing::error!(error = %inner, "repository failure");
                return Self::new(
                    StatusCode::INTERNAL_SERVER_ERROR,
                    error.code(),
                    "internal server error",
                );
            }
        };
        Self::new(status, error.code(), error.to_string())
    }
}

impl From<JsonRejection> for ApiError {
    fn from(rejection: JsonRejection) -> Self {
        let status = rejection.status();
        let code = match status {
            StatusCode::UNSUPPORTED_MEDIA_TYPE => "unsupported_media_type",
            StatusCode::UNPROCESSABLE_ENTITY => "invalid_payload",
            _ => "invalid_json",
        };
        Self::new(status, code, rejection.body_text())
    }
}

impl From<QueryRejection> for ApiError {
    fn from(rejection: QueryRejection) -> Self {
        Self::unprocessable("invalid_query", rejection.body_text())
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let body = json!({ "error": { "code": self.code, "message": self.message } });
        (self.status, Json(body)).into_response()
    }
}
