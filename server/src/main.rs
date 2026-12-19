mod config;
mod error;
mod llm;
mod social;
mod store;
mod words;

use axum::{
    body::Bytes,
    extract::{ConnectInfo, DefaultBodyLimit, Request, State},
    http::{header, HeaderMap, HeaderValue, StatusCode},
    middleware::{self, Next},
    response::Response,
    routing::{get, post},
    Json, Router,
};
use config::{clean_base, Config, Endpoint};
use error::ApiError;
use serde::Deserialize;
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    net::{IpAddr, SocketAddr},
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tower_http::services::ServeDir;
use words::Icons;

struct App {
    cfg: Config,
    http: reqwest::Client,
    icons: Icons,
    store: store::Store,
    /// 每个来源、每类接口最近一分钟的次数
    hits: Mutex<HashMap<(IpAddr, bool), (Instant, u32)>>,
}
type Shared = State<Arc<App>>;

/// 60 秒的 16k 单声道 WAV 约 1.9 MB，留一点余量。
const MAX_BODY: usize = 4 * 1024 * 1024;

impl App {
    /// 平时用服务器的配置。只有测试开关打开时，才接受测试页带来的 Key 和模型。
    fn endpoint(&self, headers: &HeaderMap, kind: &str) -> Result<Endpoint, ApiError> {
        let mut ep = if kind == "asr" {
            self.cfg.asr.clone()
        } else {
            self.cfg.llm.clone()
        };
        if self.cfg.test_panel {
            let get = |name: String| {
                headers
                    .get(name)
                    .and_then(|v| v.to_str().ok())
                    .map(str::trim)
                    .filter(|v| !v.is_empty())
            };
            // 地址和 Key 必须一起换，免得把服务器的 Key 发到别的地址
            if let Some(key) = get(format!("x-test-{kind}-key")) {
                ep.key = key.to_string();
                if let Some(base) = get(format!("x-test-{kind}-base")) {
                    ep.base = clean_base(base);
                }
                if let Some(model) = get(format!("x-test-{kind}-model")) {
                    ep.model = model.to_string();
                }
            }
        }
        if ep.ready() {
            Ok(ep)
        } else {
            Err(ApiError::new(StatusCode::SERVICE_UNAVAILABLE, "off"))
        }
    }

    async fn ask(&self, headers: &HeaderMap, system: &str, user: Value) -> Result<Value, ApiError> {
        let ep = self.endpoint(headers, "llm")?;
        llm::ask(
            &self.http,
            &ep,
            self.cfg.temperature,
            system,
            &user.to_string(),
        )
        .await
    }

    fn allow(&self, ip: IpAddr, costly: bool) -> bool {
        let mut hits = self.hits.lock().unwrap_or_else(|e| e.into_inner());
        let now = Instant::now();
        if hits.len() > 10_000 {
            hits.retain(|_, (t, _)| now.duration_since(*t) < Duration::from_secs(60));
        }
        let slot = hits.entry((ip, costly)).or_insert((now, 0));
        if now.duration_since(slot.0) >= Duration::from_secs(60) {
            *slot = (now, 0);
        }
        slot.1 += 1;
        // 同步很便宜，而且同一个场地的人可能共用一个 IP，放宽很多
        let max = if costly {
            self.cfg.rate_per_min
        } else {
            self.cfg.rate_per_min.saturating_mul(30)
        };
        slot.1 <= max
    }
}

async fn guard(
    State(app): Shared,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    req: Request,
    next: Next,
) -> Result<Response, ApiError> {
    if app.allow(addr.ip(), true) {
        Ok(next.run(req).await)
    } else {
        Err(ApiError::busy())
    }
}

async fn guard_light(
    State(app): Shared,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    req: Request,
    next: Next,
) -> Result<Response, ApiError> {
    if app.allow(addr.ip(), false) {
        Ok(next.run(req).await)
    } else {
        Err(ApiError::busy())
    }
}

fn short(s: &str, max: usize) -> Result<&str, ApiError> {
    let s = s.trim();
    if s.is_empty() {
        return Err(ApiError::quiet());
    }
    if s.chars().count() > max {
        return Err(ApiError::new(StatusCode::PAYLOAD_TOO_LARGE, "long"));
    }
    Ok(s)
}

#[derive(Deserialize)]
struct Text {
    text: String,
}

#[derive(Deserialize)]
struct Pick {
    name: String,
    #[serde(default)]
    text: String,
    #[serde(default)]
    avoid: Vec<String>,
}

async fn health(State(app): Shared) -> Json<Value> {
    Json(json!({
        "ready": app.cfg.llm.ready(),
        "voice": app.cfg.asr.ready(),
        "test": app.cfg.test_panel,
    }))
}

async fn transcribe(
    State(app): Shared,
    h: HeaderMap,
    audio: Bytes,
) -> Result<Json<Value>, ApiError> {
    if audio.is_empty() {
        return Err(ApiError::quiet());
    }
    let ep = app.endpoint(&h, "asr")?;
    let mime = h
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    let text = llm::transcribe(&app.http, &ep, audio, mime).await?;
    Ok(Json(json!({ "text": text })))
}

/// 一次问完：概括、分类、奖项名、图案编号。
async fn record(
    State(app): Shared,
    h: HeaderMap,
    Json(b): Json<Text>,
) -> Result<Json<Value>, ApiError> {
    let raw = short(&b.text, 800)?;
    let answer = app
        .ask(&h, &words::record_prompt(&app.icons), json!(raw))
        .await?;
    let r = words::check_record(&answer, &app.icons);
    if r.care {
        // 这种时候不概括，也不发奖
        return Ok(Json(json!({ "care": true })));
    }
    if r.line.is_empty() {
        return Err(ApiError::quiet());
    }
    if r.icon.is_none() {
        // 只记奖项名和类别，不记用户原话，用来决定下一批补画什么
        tracing::info!(tag = %r.tag, name = r.name.as_deref().unwrap_or("-"), "没有合适的图案");
    }
    Ok(Json(json!(r)))
}

async fn icon(
    State(app): Shared,
    h: HeaderMap,
    Json(b): Json<Pick>,
) -> Result<Json<Value>, ApiError> {
    let name = short(&b.name, 20)?;
    let avoid: Vec<String> = b.avoid.into_iter().take(20).collect();
    let text: String = b.text.chars().take(200).collect();
    let ask = json!({ "name": name, "text": text, "avoid": avoid });
    let answer = app.ask(&h, &words::icon_prompt(&app.icons), ask).await?;
    Ok(Json(
        json!({ "icon": words::check_icon(&answer, &app.icons, &avoid) }),
    ))
}

async fn polish(
    State(app): Shared,
    h: HeaderMap,
    Json(b): Json<Text>,
) -> Result<Json<Value>, ApiError> {
    let raw = short(&b.text, 800)?;
    let answer = app.ask(&h, &words::polish_prompt(), json!(raw)).await?;
    let text = words::check_polish(&answer).ok_or_else(ApiError::bad)?;
    Ok(Json(json!({ "text": text })))
}

async fn no_store(req: Request, next: Next) -> Response {
    let mut res = next.run(req).await;
    res.headers_mut()
        .insert(header::CACHE_CONTROL, HeaderValue::from_static("no-cache"));
    res
}

/// 上游返回的原始报错只给测试页看。
async fn hide_detail(State(app): Shared, req: Request, next: Next) -> Response {
    let res = next.run(req).await;
    if app.cfg.test_panel || res.status().is_success() {
        return res;
    }
    let (parts, body) = res.into_parts();
    let bytes = axum::body::to_bytes(body, 64 * 1024)
        .await
        .unwrap_or_default();
    let code = serde_json::from_slice::<Value>(&bytes)
        .ok()
        .and_then(|v| v.get("code").and_then(Value::as_str).map(str::to_string))
        .unwrap_or_else(|| "bad".into());
    let mut out = Response::new(axum::body::Body::from(json!({ "code": code }).to_string()));
    *out.status_mut() = parts.status;
    out.headers_mut().insert(
        header::CONTENT_TYPE,
        HeaderValue::from_static("application/json"),
    );
    out
}

fn router(app: Arc<App>) -> Router {
    let api = Router::new()
        .route("/transcribe", post(transcribe))
        .route("/record", post(record))
        .route("/icon", post(icon))
        .route("/polish", post(polish))
        .merge(social::open_routes())
        .route_layer(middleware::from_fn_with_state(app.clone(), guard))
        .merge(
            social::routes().route_layer(middleware::from_fn_with_state(app.clone(), guard_light)),
        )
        .route("/health", get(health))
        .layer(middleware::from_fn_with_state(app.clone(), hide_detail))
        .layer(DefaultBodyLimit::max(MAX_BODY));
    Router::new()
        .nest("/api", api)
        .fallback_service(ServeDir::new(&app.cfg.web_dir))
        .layer(middleware::from_fn(no_store))
        .with_state(app)
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    dotenvy::from_path(concat!(env!("CARGO_MANIFEST_DIR"), "/.env")).ok();
    dotenvy::dotenv().ok();
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()),
        )
        .init();

    let cfg = Config::from_env();
    let icons = Icons::parse(include_str!("../../web/icons.json"))?;
    let http = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(10))
        .timeout(Duration::from_secs(40))
        .redirect(reqwest::redirect::Policy::none())
        .build()?;
    let store = store::Store::open(&cfg.db)?;
    let listener = tokio::net::TcpListener::bind(&cfg.bind).await?;
    let addr = listener.local_addr()?;
    tracing::info!(
        "打开 http://localhost:{}  图案 {} 个",
        addr.port(),
        icons.len()
    );
    if !cfg.llm.ready() {
        tracing::warn!("还没填 LLM_KEY，App 只能用示例数据。复制 .env.example 为 .env 再填");
    }
    if cfg.test_panel {
        tracing::warn!(
            "模型测试页已打开：http://localhost:{}/?test  正式使用请设 TEST_PANEL=0",
            addr.port()
        );
        if !addr.ip().is_loopback() {
            return Err("TEST_PANEL=1 时只能监听 127.0.0.1".into());
        }
    }
    let app = Arc::new(App {
        cfg,
        http,
        icons,
        store,
        hits: Mutex::default(),
    });
    axum::serve(
        listener,
        router(app).into_make_service_with_connect_info::<SocketAddr>(),
    )
    .with_graceful_shutdown(async {
        tokio::signal::ctrl_c().await.ok();
    })
    .await?;
    Ok(())
}
