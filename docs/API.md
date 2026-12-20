# 后端接口

源码在 `server/src/`。页面和 App 用同一套接口。没有注册登录，每台手机自动领一个匿名令牌。寄出的标题和原话存在 SQLite 文件里（默认 `server/data/jiang.db`）；录音不保存。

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
{"line":"今天和伴侣修好了阳台灯，总算不用摸黑了","tag":"生活","care":false,"name":"灯亮了奖","icon":"light_bulb","cite":"灯一亮，屋里都暖了。"}
{"care":true}
```

- 先看 `care`。为 `true` 时没有其他字段，所以解码时其他字段都要是可选的。
- `line` 是标题，最长 44 字，里面可以有逗号和顿号。
- `tag` 一定是这八个之一：学习 生活 情绪 职场 干饭 熬夜 运动 小事。
- `name` 可能是 `null`：寄出时也传 `null`。
- `icon` 可能是 `null`：寄出时也传 `null`。
- `cite` 是 AI 按原话写的颁奖词，可能是 `null`。**只给演示用**，真的寄送不要显示，也不要上传。
- 若 `name` 正好是预设奖项，用预设外观，忽略 `icon`。

### 匿名寄送和颁奖

除 `POST /api/me` 外，都要带 `Authorization: Bearer <token>`。

| 接口 | 发送 | 成功返回 |
| --- | --- | --- |
| `POST /api/me` | `{"seed":0…26}` | `{"token":"…"}`，只返回这一次 |
| `DELETE /api/me` | | `{"ok":true}`，删掉这个人和寄出的所有话 |
| `POST /api/planes` | `{"key","line","raw","tag","name","icon"}` | `{"id":12}` |
| `GET /api/sync` | | 见下 |
| `POST /api/planes/{id}/award` | `{"name","cite","spec"}` | `{"ok":true}` |
| `POST /api/planes/{id}/open` | `{}` | `{"ok":true}` |

```json
{"feed":[{"id":12,"seed":3,"line":"标题","raw":"原话","tag":"运动","name":"边走边跑奖","icon":"shoe"}],
 "planes":[{"id":9,"key":"…","line":"标题","raw":"原话","tag":"小事","at":1800000000000,
   "award":{"name":"灯亮了奖","cite":"颁奖词","spec":{"shape":"round","fill":"#ecc98f","band":"#a5683f","deco":"dots","icon":"star"}}}]}
```

- `feed` 是陌生人还没得奖的话，最多 30 句，不含自己的。`planes` 是自己还没收下的，没人颁奖时 `award` 和 `at` 是 `null`。
- `key` 由手机随机生成（32 位十六进制），断网重发时用同一个，后端不会存两份。
- 长度上限：`line` 60、`raw` 800、`name` 20、`cite` 120 字。`spec` 每一项只能是 `docs/ref/data/badge.json` 和图案库里的值，否则返回 `bad`。收到的 `spec` 也要查一遍再画。
- 电话、证件号、邮箱、网址在后端盖成「＊＊」，再给陌生人看。自己手机里存的原话不变。
- 什么时候同步：第一次起名后；App 在前台时每 5 秒，失败后 15 秒；回到前台时马上。在后台不同步。
- 每次同步的顺序：删除旧账号 → 没有令牌就领 → 寄出没寄的 → 告诉后端已收下的 → `GET /api/sync`。
- 收下奖章时，先存进本机，再调 `open`。`open` 失败就记着下次再发，期间 `sync` 又给了同一架也不能重复得奖。
- 返回 `who` 说明后端不认识这个令牌：重新领一个，把还没得奖的重新寄出。
- 「从头开始」时没连上网：记下旧令牌，联网后先删掉。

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
| who | 401 | 令牌不对 |
| taken | 409 | 已经有人颁过奖 |
| gone | 404 | 这句话已经删掉，或是自己的 |
| db | 500 | 数据库出错 |

返回体不是 JSON 时按 `bad` 处理。App 自己连不上是 `net`，自己超时是 `slow`。不要自动重试，由用户决定。

## 录音

- WAV，PCM 16 位，16 kHz，单声道。60 秒约 1.9 MB。
- 峰值低于 0.008（满幅为 1）算没声音，本地直接当 `quiet`，不发请求。
- 用 `AVAudioRecorder` 就够，它能直接写这种格式，也能给音量。音频会话用 `.record`，录完马上停用，让别的 App 恢复播放。
- 来电、切到后台、耳机拔出：当作松手，已录的部分照常处理。
- `NSMicrophoneUsageDescription` 写「用来把你说的话变成文字」。

## 已知的缺口

1. **调用模型的接口没有身份验证**，领匿名令牌也没有门槛。一旦放到公网，谁都能调用并花掉模型额度。上线前必须补，可考虑 App Attest 加按设备限额。本地开发不受影响。
2. 限流按来源 IP。放在反向代理后面时，所有人会算成同一个 IP，要改成读取可信代理传来的地址。
3. 还没用真实 Key 测过，只用模拟服务测过全流程。新的标题规则对真实模型的效果也还没看过。
4. 没有内容过滤、举报和屏蔽。陌生人能互相看到内容，苹果审核指南 1.2 要求有，上架前必须补。
5. 没有清理机制：没人颁奖的话会一直留着。

## 实体奖牌（蓝牙）

- 配对、连接和设备要改什么，都在 `HARDWARE.md`。
- 用来「靠近就打开」、调画面方向，以及自动放进最多 10 枚奖章。
- 打开奖章时：已经连着就直接算靠近；没连着就等 `connect`。离开页面不断开连接。
- 网页版用 Web Bluetooth，要用 Chrome 或 Edge；刷新页面后要点一次「再连一次」。Safari 和 Firefox 不支持，点「添加硬件」会提示。只用模拟设备测过，**没有用真的设备测过**。
