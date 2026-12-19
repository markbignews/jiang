use axum::{
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde_json::json;

/// 前端按 code 显示提示语；detail 只在测试开关打开时返回。
#[derive(Debug, Clone)]
pub struct ApiError {
    pub status: StatusCode,
    pub code: &'static str,
    pub detail: Option<String>,
}

impl ApiError {
    pub fn new(status: StatusCode, code: &'static str) -> Self {
        Self {
            status,
            code,
            detail: None,
        }
    }
    pub fn with(mut self, detail: impl Into<String>) -> Self {
        self.detail = Some(detail.into().chars().take(160).collect());
        self
    }
    /// 没有听到内容
    pub fn quiet() -> Self {
        Self::new(StatusCode::UNPROCESSABLE_ENTITY, "quiet")
    }
    /// 模型回答不合格式
    pub fn bad() -> Self {
        Self::new(StatusCode::BAD_GATEWAY, "bad")
    }
    /// 请求太频繁
    pub fn busy() -> Self {
        Self::new(StatusCode::TOO_MANY_REQUESTS, "busy")
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (
            self.status,
            Json(json!({ "code": self.code, "detail": self.detail })),
        )
            .into_response()
    }
}
