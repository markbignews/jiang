//! 把话寄给陌生人、给陌生人颁奖。除了开户，都要带 `Authorization: Bearer <token>`。

use crate::{
    error::ApiError,
    store::{Plane, Spec},
    words::{mask, TAGS},
    App, Shared,
};
use axum::{
    extract::{Path, State},
    http::{header, HeaderMap, StatusCode},
    routing::{get, post},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

type Reply = Result<Json<Value>, ApiError>;

fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as i64)
}

fn me(app: &App, h: &HeaderMap) -> Result<i64, ApiError> {
    let token = h
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .ok_or_else(|| ApiError::new(StatusCode::UNAUTHORIZED, "who"))?;
    app.store.who(token)
}

/// 去掉换行等控制字符，检查长度。
fn clean(s: &str, max: usize) -> Result<String, ApiError> {
    let s: String = s
        .chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .collect();
    crate::short(&s, max).map(str::to_string)
}

fn ok() -> Reply {
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
struct Cat {
    #[serde(default)]
    seed: u32,
}
#[derive(Deserialize)]
struct Line {
    key: String,
    line: String,
    raw: String,
    tag: String,
    name: Option<String>,
    icon: Option<String>,
}
#[derive(Deserialize)]
struct Award {
    name: String,
    cite: String,
    spec: Spec,
}

async fn join(State(app): Shared, Json(b): Json<Cat>) -> Reply {
    let token = app.store.join(b.seed % 27, now())?;
    Ok(Json(json!({ "token": token })))
}
async fn leave(State(app): Shared, h: HeaderMap) -> Reply {
    app.store.leave(me(&app, &h)?)?;
    ok()
}
async fn send(State(app): Shared, h: HeaderMap, Json(b): Json<Line>) -> Reply {
    let me = me(&app, &h)?;
    let key = clean(&b.key, 40)?;
    let (line, raw) = (mask(&clean(&b.line, 60)?), mask(&clean(&b.raw, 800)?));
    if !TAGS.contains(&b.tag.as_str()) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "bad"));
    }
    let name = b.name.and_then(|n| clean(&n, 20).ok());
    let icon = b.icon.filter(|i| app.icons.has(i));
    let p = Plane {
        key: &key,
        line: &line,
        raw: &raw,
        tag: &b.tag,
        name: name.as_deref(),
        icon: icon.as_deref(),
    };
    Ok(Json(json!({ "id": app.store.send(me, &p, now())? })))
}
async fn award(
    State(app): Shared,
    h: HeaderMap,
    Path(id): Path<i64>,
    Json(b): Json<Award>,
) -> Reply {
    let me = me(&app, &h)?;
    if !b.spec.valid(app.icons.has(&b.spec.icon)) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "bad"));
    }
    let (name, cite) = (clean(&b.name, 20)?, mask(&clean(&b.cite, 120)?));
    app.store.award(me, id, &name, &cite, &b.spec, now())?;
    ok()
}
async fn opened(State(app): Shared, h: HeaderMap, Path(id): Path<i64>) -> Reply {
    app.store.opened(me(&app, &h)?, id, now())?;
    ok()
}
async fn sync(State(app): Shared, h: HeaderMap) -> Reply {
    Ok(Json(app.store.sync(me(&app, &h)?)?))
}

/// 不带令牌就能调，限流要严。
pub fn open_routes() -> Router<Arc<App>> {
    Router::new().route("/me", post(join))
}
pub fn routes() -> Router<Arc<App>> {
    Router::new()
        .route("/me", axum::routing::delete(leave))
        .route("/planes", post(send))
        .route("/planes/{id}/award", post(award))
        .route("/planes/{id}/open", post(opened))
        .route("/sync", get(sync))
}
