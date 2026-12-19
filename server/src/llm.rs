//! 调用上游模型。只认 OpenAI 格式，所以 GPT、DeepSeek、MiniMax、Whisper 等都能接。
use crate::{config::Endpoint, error::ApiError};
use axum::{body::Bytes, http::StatusCode};
use reqwest::{multipart, Client, RequestBuilder};
use serde_json::{json, Value};

async fn send(req: RequestBuilder) -> Result<Value, (u16, ApiError)> {
    let up = |status, code| ApiError::new(status, code);
    let res = req.send().await.map_err(|e| {
        let err = if e.is_timeout() {
            up(StatusCode::GATEWAY_TIMEOUT, "slow")
        } else {
            up(StatusCode::BAD_GATEWAY, "net")
        };
        (0, err)
    })?;
    let status = res.status().as_u16();
    let text = res
        .text()
        .await
        .map_err(|_| (0, up(StatusCode::BAD_GATEWAY, "net")))?;
    let body: Option<Value> = serde_json::from_str(&text).ok();
    if (200..300).contains(&status) {
        return body.ok_or((status, up(StatusCode::BAD_GATEWAY, "path")));
    }
    let msg = body
        .as_ref()
        .and_then(|b| b.pointer("/error/message").or_else(|| b.get("message")))
        .and_then(Value::as_str)
        .unwrap_or("");
    let err = match status {
        401 | 403 => up(StatusCode::BAD_GATEWAY, "key"),
        402 | 429 => up(StatusCode::SERVICE_UNAVAILABLE, "busy"),
        400 | 404 | 422 => up(StatusCode::BAD_GATEWAY, "path"),
        _ => up(StatusCode::BAD_GATEWAY, "bad"),
    };
    Err((status, err.with(format!("{status} {msg}"))))
}

/// 从回答里取出 JSON 对象，容忍思考过程和代码块包裹。
pub fn extract_json(text: &str) -> Option<Value> {
    let text = text.rsplit("</think>").next().unwrap_or(text);
    let (a, b) = (text.find('{')?, text.rfind('}')?);
    if a > b {
        return None;
    }
    serde_json::from_str::<Value>(&text[a..=b])
        .ok()
        .filter(Value::is_object)
}

/// 问一个问题，要一个 JSON 对象。格式不对时再问一次。
pub async fn ask(
    http: &Client,
    ep: &Endpoint,
    temperature: f32,
    system: &str,
    user: &str,
) -> Result<Value, ApiError> {
    let url = format!("{}/chat/completions", ep.base);
    let messages = json!([{"role":"system","content":system},{"role":"user","content":user}]);
    let plain = json!({"model": ep.model, "messages": messages});
    let mut tuned = plain.clone();
    tuned["temperature"] = json!((temperature * 100.0).round() as f64 / 100.0);
    tuned["response_format"] = json!({"type": "json_object"});

    let mut body = &tuned;
    for _ in 0..2 {
        let mut res = send(http.post(&url).bearer_auth(&ep.key).json(body)).await;
        // 有的模型不接受温度或 JSON 模式，退回最基本的参数
        if matches!(res, Err((400 | 422, _))) && std::ptr::eq(body, &tuned) {
            body = &plain;
            res = send(http.post(&url).bearer_auth(&ep.key).json(body)).await;
        }
        let value = res.map_err(|(_, e)| e)?;
        let answer = value
            .pointer("/choices/0/message/content")
            .and_then(Value::as_str)
            .unwrap_or("");
        if let Some(found) = extract_json(answer) {
            return Ok(found);
        }
    }
    Err(ApiError::bad())
}

/// 录音转文字。
pub async fn transcribe(
    http: &Client,
    ep: &Endpoint,
    audio: Bytes,
    mime: &str,
) -> Result<String, ApiError> {
    let name = match mime.split(';').next().unwrap_or("").trim() {
        "audio/webm" => "a.webm",
        "audio/mp4" => "a.mp4",
        "audio/ogg" => "a.ogg",
        _ => "a.wav",
    };
    let file = multipart::Part::stream(audio).file_name(name);
    let form = multipart::Form::new()
        .part("file", file)
        .text("model", ep.model.clone())
        .text("language", "zh")
        .text("response_format", "json");
    let url = format!("{}/audio/transcriptions", ep.base);
    let value = send(http.post(url).bearer_auth(&ep.key).multipart(form))
        .await
        .map_err(|(_, e)| e)?;
    let text = value
        .get("text")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim();
    if text.is_empty() {
        return Err(ApiError::quiet());
    }
    Ok(text.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_json_inside_noise() {
        let v = extract_json("<think>{不要这个}</think>```json\n{\"a\":1}\n```").unwrap();
        assert_eq!(v["a"], 1);
        assert!(extract_json("我不会写诗").is_none());
        assert!(extract_json("} {").is_none());
    }
}
