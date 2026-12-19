use std::env;

/// 一个兼容 OpenAI 格式的接口。
#[derive(Clone)]
pub struct Endpoint {
    pub base: String,
    pub key: String,
    pub model: String,
}

impl Endpoint {
    pub fn ready(&self) -> bool {
        !self.key.is_empty() && !self.model.is_empty()
    }
}

#[derive(Clone)]
pub struct Config {
    pub llm: Endpoint,
    pub asr: Endpoint,
    pub temperature: f32,
    pub bind: String,
    pub rate_per_min: u32,
    pub test_panel: bool,
    pub web_dir: String,
    pub db: String,
}

fn var(name: &str, default: &str) -> String {
    match env::var(name) {
        Ok(v) if !v.trim().is_empty() => v.trim().to_string(),
        _ => default.to_string(),
    }
}

/// 去掉末尾的斜杠和误填的完整路径，只留到 /v1。
pub fn clean_base(raw: &str) -> String {
    let mut s = raw.trim().trim_end_matches('/');
    for tail in ["/chat/completions", "/audio/transcriptions"] {
        s = s.strip_suffix(tail).unwrap_or(s);
    }
    s.trim_end_matches('/').to_string()
}

impl Config {
    pub fn from_env() -> Self {
        let llm = Endpoint {
            base: clean_base(&var("LLM_BASE", "https://api.openai.com/v1")),
            key: var("LLM_KEY", ""),
            model: var("LLM_MODEL", "gpt-4o-mini"),
        };
        let asr_base = clean_base(&var("ASR_BASE", &llm.base));
        // 只有同一家才沿用文字模型的 Key，免得把 Key 发给别的平台
        let inherited = if asr_base == llm.base { &llm.key } else { "" };
        let asr = Endpoint {
            key: var("ASR_KEY", inherited),
            base: asr_base,
            model: var("ASR_MODEL", "gpt-4o-mini-transcribe"),
        };
        Self {
            llm,
            asr,
            temperature: var("LLM_TEMPERATURE", "0.2").parse().unwrap_or(0.2),
            bind: var("BIND", "127.0.0.1:8000"),
            rate_per_min: var("RATE_PER_MIN", "40").parse().unwrap_or(40),
            test_panel: var("TEST_PANEL", "0") == "1",
            web_dir: var("WEB_DIR", concat!(env!("CARGO_MANIFEST_DIR"), "/../web")),
            db: var(
                "DB_PATH",
                concat!(env!("CARGO_MANIFEST_DIR"), "/data/jiang.db"),
            ),
        }
    }
}
