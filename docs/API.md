# 后端接口

源码在 `server/src/`，约 800 行。页面和 App 用同一套接口。没有登录，没有数据库，不保存任何用户内容。

## 连接

| 场景 | 后端 `BIND` | App 里的地址 |
| --- | --- | --- |
| 模拟器 | `127.0.0.1:8000`（默认） | `http://localhost:8000` |
| 真机调试 | `0.0.0.0:8000` | `http://你的Mac名.local:8000` |
| 上线 | 放在 https 反向代理后面 | `https://…` |

- 地址放在 xcconfig，Debug 和 Release 分开。Release 必须是 https，没填就让构建失败。
- 真机调试用 `.local` 名字，不要用 IP：iOS 17 起系统默认不允许直连 IP。只在 Debug 的 Info.plist 打开 `NSAllowsLocalNetworking`，并写 `NSLocalNetworkUsageDescription`。不要用 `NSAllowsArbitraryLoads`。
- 真机调试时 `TEST_PANEL` 必须是 0，否则后端拒绝在局域网监听。

## 接口

除录音外都发 `Content-Type: application/json`。App 端超时 60 秒。

| 接口 | 发送 | 成功返回 |
| --- | --- | --- |
| `GET /api/health` | | `{"ready":true,"voice":true,"test":false}` |
| `POST /api/transcribe` | 录音文件本身，`Content-Type: audio/wav`，最大 4 MB，不是 multipart | `{"text":"原话"}` |
| `POST /api/record` | `{"text":"原话"}`，最多 800 字 | 见下 |
| `POST /api/icon` | `{"name":"奖项名","text":"颁奖词","avoid":["key"]}`，`name` 最多 20 字 | `{"icon":"key"}` 或 `{"icon":null}` |
| `POST /api/polish` | `{"text":"原话"}`，最多 800 字 | `{"text":"整理后"}` |

`ready` 是文字模型配好了，`voice` 是语音识别配好了。`test` 与 App 无关，忽略。

`/api/record` 有两种成功返回：

```json
{"line":"今天和伴侣修好了阳台灯","tag":"生活","care":false,"name":"灯亮了奖","icon":"light_bulb"}
{"care":true}
```

- 先看 `care`。为 `true` 时没有其他字段，所以解码时其他字段都要是可选的。
- `tag` 一定是这八个之一：学习 生活 情绪 职场 干饭 熬夜 运动 小事。
- `name` 可能是 `null`：用这一类的预设奖项，取第 `新编号 % 3` 个。
- `icon` 可能是 `null`：按 `DRAWING.md` 第 5 节的规则选。
- 若 `name` 正好是预设奖项，用预设外观，忽略 `icon`。

失败时返回非 2xx 和 `{"code":"…"}`：

| code | HTTP | 意思 |
| --- | --- | --- |
| off | 503 | 后端没填 Key |
| key / path | 502 | 后端的 Key 或模型配错了 |
| busy | 429 / 503 | 请求太频繁，或上游额度用完 |
| slow | 504 | 上游超时 |
| net / bad | 502 | 连不上上游，或模型答得不对 |
| quiet | 422 | 没内容 |
| long | 413 | 太长 |

返回体不是 JSON 时按 `bad` 处理。App 自己连不上是 `net`，自己超时是 `slow`。不要自动重试，由用户决定。

## 录音

- WAV，PCM 16 位，16 kHz，单声道。60 秒约 1.9 MB。
- 峰值低于 0.008（满幅为 1）算没声音，本地直接当 `quiet`，不发请求。
- 用 `AVAudioRecorder` 就够，它能直接写这种格式，也能给音量。音频会话用 `.record`，录完马上停用，让别的 App 恢复播放。
- 来电、切到后台、耳机拔出：当作松手，已录的部分照常处理。
- `NSMicrophoneUsageDescription` 写「用来把你说的话变成文字」。

## 已知的缺口

1. **接口没有任何身份验证。** 一旦放到公网，谁都能调用并花掉模型额度。上线前必须补，可考虑 App Attest 加按设备限额。本地开发不受影响。
2. 限流按来源 IP。放在反向代理后面时，所有人会算成同一个 IP，要改成读取可信代理传来的地址。
3. 还没用真实 Key 测过，只用模拟服务测过全流程。
