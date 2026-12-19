# 奖奖 JIANG

- `web/`：手机页面。`icons.json` 是图案库，前后端共用。
- `docs/`：规格和 iOS 版交接资料。交给 Codex 时从 `CODEX_PROMPT.md` 开始。
- `server/`：Rust 后端。提供页面，并代替页面去调用模型，Key 只放在服务器上。

## 运行

第一次先装 Rust：<https://rustup.rs>

```bash
cd server
cp .env.example .env   # 打开 .env，填 LLM_KEY 和模型
cargo run --release
```

然后打开 <http://localhost:8000>。没填 Key 也能打开，说话时会问要不要先用示例。

手机要用 https 才给麦克风权限，部署时在前面加一层带证书的反向代理。注意：限流按来源 IP 计算，放在代理后面时所有人会算成同一个 IP，需要在代理上另做限流。

## 换模型

改 `.env`，重启即可，不用改代码。文字和语音可以用两家平台，都要兼容 OpenAI 格式：

| 用途 | 变量 | 需要的接口 |
| --- | --- | --- |
| 文字 | `LLM_BASE` `LLM_KEY` `LLM_MODEL` | `/chat/completions` |
| 语音 | `ASR_BASE` `ASR_KEY` `ASR_MODEL` | `/audio/transcriptions` |

语音换了平台，就必须填那家的 `ASR_KEY`。

## 测试模型（平时看不到）

1. `.env` 里设 `TEST_PANEL=1`，重启。
2. 打开 <http://localhost:8000/?test>，进「设置 → 模型测试」，可以临时换 Key 和模型。

两个条件缺一个，入口就不出现。打开后只能在本机访问。填的 Key 只留在当前标签页。正式使用设回 `0`。

## 接口

| 路径 | 发送 | 返回 |
| --- | --- | --- |
| `GET /api/health` | | `ready` `voice` `test` |
| `POST /api/transcribe` | 录音文件本身 | `text` |
| `POST /api/record` | `{"text"}` | `line` `tag` `name` `icon`，或 `{"care":true}` |
| `POST /api/icon` | `{"name","text","avoid"}` | `icon`，可能是 `null` |
| `POST /api/polish` | `{"text"}` | `text` |

出错时返回 `{"code"}`，页面按它显示提示。用户原话不写进日志，也不保存在服务器。

## 加图案

在 `web/icons.json` 加一项：`g` 类别，`k` 关键词，`d` 是 48×48 格子里的线条。然后重新编译后端，并改掉 `words.rs` 测试里的总数。

没挑到图案时，后端日志会出现「没有合适的图案」和奖项名，可以据此决定补画什么。

## 还没做

账号、真实好友、服务器端保存数据、连接桌面设备。小猫和奖章目前存在浏览器里，好友是示例。
