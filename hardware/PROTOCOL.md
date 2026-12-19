# HoloCubic ESP32-S3R8 BLE 通信对接协议
版本 1.1（面向前端与后端联调）　2026-12-18

## 1 对接范围与前后端分工

### 1.1 设备与实现范围

本协议对应 ESP32-S3R8 的独立 `BLE Img` 固件入口。设备开机直接进入该入口，连接与播放由同一主循环处理。前后端应按本协议发送完整媒体文件，设备不直接下载云端 URL，也不接收 GIF 或视频原文件。

表 1-1 设备与固件基线

| 对象 | 当前配置 |
| --- | --- |
| 芯片与内存 | ESP32-S3R8，8 MB Flash，8 MB PSRAM。 |
| 屏幕 | ST7789，240×240 像素，棱镜显示；默认旋转值 4，默认背光 80%。 |
| BLE 协议实现 | Arduino，NimBLE-Arduino 1.4.3。 |
| 解码与保存 | TJpg_Decoder 1.1.0 解码 JPEG；完整媒体保存在 SPIFFS，运行时放入 PSRAM。 |

### 1.2 云端、移动端与设备职责

- **后端**：后端把素材转为 240×240 Baseline JPEG。后端把动图逐帧转码并打包为 `HCA1`，计算完整文件的 IEEE CRC32，再把二进制和元数据交给前端。
- **前端**：Android 或 iOS 移动端负责通过 BLE 连接设备。前端下载完整文件，按 `READY` 分包和流控，展示状态，并发送在线调参命令。
- **设备**：设备把接收数据写入 PSRAM 缓冲。设备在 `END` 后核对长度、CRC32 和媒体格式，落盘后显示静图或循环解码动图。

后端集中转码可以减少手机端跨平台编解码差异。前端只需透传已经封装好的二进制，并保留文件长度与 CRC32。设备同一时间只接收一份媒体，前端必须串行提交传输任务。


## 2 连接参数、粘包与拆包处理规范

### 2.1 BLE 扫描与特征

表 2-1 BLE 参数

| 名称 | 值 | 用途 |
| --- | --- | --- |
| 广播名 | `HoloCubic-BLE` | 供用户识别设备。 |
| Service UUID | `7a100001-6b36-4d47-a531-6cf3e591a100` | 服务发现。讲奖固件广播的是每款自己的 ID（见 `jiang-app/docs/HARDWARE.md`），这个 UUID 在扫描回应里。 |
| CONTROL UUID | `7a100002-6b36-4d47-a531-6cf3e591a100` | WRITE 命令；NOTIFY 回复。 |
| DATA UUID | `7a100003-6b36-4d47-a531-6cf3e591a100` | WRITE 或 WRITE_NR 原始媒体数据。 |
| 设备 MTU 目标 | `517` | 实际值由连接双方协商，DATA 上限为 500 B。 |
| 连接间隔请求 | 7.5～15 ms | latency=0，监督超时 4 s；最终参数由主机决定。 |

**iOS 扫描必须按 Service UUID 过滤。** 固件把该 UUID 放入广播，并启用扫描响应。前端应以服务发现结果识别协议，名称用于展示，不能代替服务与特征核对。

### 2.2 换行、写入边界与回复拼接

- **BLE 命令**：前端写 CONTROL 时，**绝不能带 `\r` 或 `\n`**。前端用一次普通特征写入发送一条 ASCII 命令，长度控制在 1..79 B，不能包含 NUL。
- **设备回复**：CONTROL Notify 回复**以 `\n` 结尾**。前端必须累计收到的字节，按 LF 拆出完整回复行，再解析 JSON 或状态文本。

固件对 `INFO`、`END`、`ABORT` 等无参数命令使用精确 `strcmp` 匹配。因此 `INFO\n` 写入 BLE 后会得到 `ERR COMMAND`。部分带参数命令用 `sscanf`，可能容忍尾部空白，但前端仍必须执行统一的不带换行约定。

BLE 普通特征写入保留一次写入的消息边界，两次命令写入不会拼成一条命令。前端仍需把媒体拆成多个 DATA 写入，每包不超过实际 `MTU - 3`。DATA 中只有原始字节，不添加包头、序号或分隔符。

固件的 CONTROL Notify 会把整行回复按实际 `MTU - 3` 拆片。一个 INFO JSON 可能跨多个 Notify，末尾 LF 也可能单独占片。前端应先拼接再拆行，不能把一次 Notify 当成一条完整回复。

```javascript
let rxBuffer = '';
function ingest(text) {
  rxBuffer += text;
  let end;
  while ((end = rxBuffer.indexOf('\n')) >= 0) {
    onLine(rxBuffer.slice(0, end).replace(/\r$/, ''));
    rxBuffer = rxBuffer.slice(end + 1);
  }
}
```

### 2.3 Android 与 iOS 握手

表 2-2 平台连接顺序

| 平台 | 前端操作顺序 | DATA 单包长度 |
| --- | --- | --- |
| Android | 按 Service 扫描并连接；发现服务；主动 `requestMtu(517)`；等待 MTU 回调；启用 CONTROL Notify 并确认 CCCD 写入完成；再发 INFO。 | `min(READY chunk, 实际 MTU - 3)`，最多 500 B。 |
| iOS | 使用 CoreBluetooth 按 Service 扫描；连接并发现服务、特征；启用 CONTROL Notify 并等订阅回调；再发 INFO。iOS 自动协商 MTU，应用不能手动设置。 | `min(READY chunk, maximumWriteValueLength(for: 写入类型))`，最多 500 B。 |

前端应串行执行服务发现、订阅和有响应写入，等待相应操作回调完成。订阅成功后，前端先发送 `INFO` 验证回复拆行，再发送 START。CONTROL 只提供 WRITE，因此控制命令使用 Write With Response。

前端必须等 `READY <chunk>` 后才发送 DATA。固件返回的 BLE chunk 是 `min(500, 实际 MTU - 3)`，未提升 MTU 时通常为 20 B。前端应同时遵守平台的实际写入长度，最后一包按剩余长度发送。

设备主动请求短连接间隔，并把本地 MTU 目标设为 517。iOS 常见单包约 182 B，Android 常见约 244～500 B，实际值以 READY 和平台 API 为准。前端不能把 MTU 目标当作本次已协商成功的包长。

## 3 控制指令、状态返回与错误码

### 3.1 指令格式与成功回复

前端命令使用 ASCII、大写关键字和单个空格分隔参数。下表中的尖括号表示需要替换的值，不属于线上报文。回复示例均省略末尾 LF，真实接收必须按第 2 节拆行。

表 3-1 控制命令

| 指令 | 参数和行为 | 成功回复原文 |
| --- | --- | --- |
| `INFO` | 无参数；查询当前设备状态，接收期间也可查询。 | 12 键 JSON，见表 3-3。 |
| `START <bytes> <crc32>` | bytes 为十进制 1..131072；crc32 为完整 JPEG 的 32 位十六进制 CRC，推荐 8 位且无 0x 前缀。 | `READY <chunk>` |
| `START_ANIM <bytes> <crc32>` | bytes 为十进制 1..1048576；crc32 覆盖完整 HCA1 文件。 | `READY <chunk>` |
| `END` | 提交当前接收的完整文件，触发校验、保存和首帧解码。 | `OK IMAGE ...` 或 `OK ANIM ...`，完整格式见表 3-2。 |
| `ABORT` | 中止接收并释放上传缓冲；已有媒体保留，无传输时也可执行。 | `OK ABORT` |
| `CFG ROT <0..7>` | 十进制旋转值；低 2 位选择四个方向，高位增加棱镜镜像；默认 4，写入 NVS 并重绘。 | `OK ROT <value>` |
| `CFG BL <0..100>` | 十进制背光百分比；0 熄灭，100 最亮；默认 80，写入 NVS。 | `OK BL <value>` |
| `CFG RGB <RRGGBB>` | 恰好 6 个十六进制字符，可大小写；000000 关灯；仅本次运行生效。 | `OK RGB <RRGGBB>`，保留输入大小写。 |
| `PAUSE` | 设置暂停标记；动图停止自动换帧，静图和空闲状态也返回成功。 | `OK PAUSE` |
| `RESUME` | 清除暂停标记，并将下一帧时间设为当前时间。 | `OK RESUME` |
| `CLEAR` | 中止接收，删除保存媒体及临时文件，释放播放缓冲，返回空闲页。 | `OK CLEAR` |

表 3-2 END 成功回复格式

| 类型 | 完整文本，不含末尾 LF |
| --- | --- |
| 静图 | `OK IMAGE bytes=<N> frames=1 crc=PASS file=/ble_img.jpg decode=OK` |
| 动图 | `OK ANIM bytes=<N> frames=<F> crc=PASS file=/ble_anim.hca decode=OK` |

### 3.2 INFO JSON 与字段

以下 JSON 展示 INFO 的完整结构，数值仅作示例。前端不能把空闲 PSRAM 或 uptime 固定为常量。INFO 中 `bytes` 是当前播放媒体长度，不是正在上传的进度。

```json
{
  "chip": "ESP32-S3",
  "psram_free": 8329323,
  "mode": "anim",
  "frames": 8,
  "rot": 4,
  "bl": 80,
  "rgb": "002020",
  "ble": "connected",
  "paused": false,
  "rendered": 2,
  "bytes": 48663,
  "uptime_ms": 2603
}
```

表 3-3 INFO 全部字段

| 键 | JSON 类型 | 含义 |
| --- | --- | --- |
| `chip` | string | 当前固定为 ESP32-S3。 |
| `psram_free` | number | 当前空闲 PSRAM 字节数。 |
| `mode` | string | idle、image 或 anim，表示当前播放媒体。 |
| `frames` | number | 空闲为 0，静图为 1，动图为 1..120。 |
| `rot` | number | 当前旋转与镜像值 0..7。 |
| `bl` | number | 当前背光百分比 0..100。 |
| `rgb` | string | 当前 RGB，6 位大写十六进制，不含 #。 |
| `ble` | string | connected 或 advertising；表示 BLE 连接标记。 |
| `paused` | boolean | 当前暂停标记，独立于 mode。 |
| `rendered` | number | 本次开机累计成功解码次数，重绘也增加，上传或 CLEAR 不归零。 |
| `bytes` | number | 当前播放媒体总字节数；空闲为 0。 |
| `uptime_ms` | number | 本次开机的毫秒计时，来自 32 位 millis。 |

### 3.3 状态返回与错误恢复

表 3-4 传输状态返回

| 返回 | 含义与前端动作 |
| --- | --- |
| `READY <chunk>` | 上传缓冲已分配，前端可以开始发送；chunk 是本次单包上限。 |
| `PROG <got> <total>` | BLE 已写入 PSRAM 的累计字节数；距上次报告达到 8192 B 时发出，且 got 等于 total 时必发一次。 |
| `OK ...` | 对应操作完成；只有 END 的 OK 才表示媒体完成保存和首帧解码。 |

表 3-5 协议错误码与恢复动作

| 返回 | 触发条件 | 前端恢复动作 |
| --- | --- | --- |
| `ERR COMMAND` | 未识别命令；参数或 RGB 格式错误；命令为空、超长或含 NUL。 | 核对大小写、参数和换行；上传中收到该错时先停止本次发送，再发 ABORT。 |
| `ERR BUSY` | 已有传输时再次 START。 | 结束或 ABORT 当前传输，再重发 START。 |
| `ERR SIZE` | START 参数不能解析，长度为 0，超过媒体上限，或出现多余非空白参数。 | 后端降低 JPEG 大小或帧数；重新核对 bytes 和 CRC 文本。 |
| `ERR FS` | SPIFFS 未就绪；写入、保存或文件改名失败。 | 停止发送并保留原始文件；查询状态，再重启检查。 |
| `ERR PSRAM` | START 所需的 PSRAM 上传缓冲分配失败。 | 缩小文件后重试；旧媒体也占 PSRAM，允许清空旧媒体时才发 CLEAR。 |
| `ERR STATE` | 无接收时 END；DATA 不在本次 BLE 接收态。 | 停止 DATA；确认 READY；完成清理后重新 START。 |
| `ERR LEN` | END 时累计长度不等于声明值；DATA 空包、超 chunk 或超剩余长度。 | 丢弃本次发送进度；修正分包和计数，从 START 重新传完整文件。 |
| `ERR CRC` | 完整接收数据的 CRC32 与 START 声明值不符。 | 核对 CRC 算法与原始二进制；修正后整文件重传。 |
| `ERR JPEG` | 静图头尾、尺寸或 JPEG 解析失败。 | 后端重新转码为 Baseline JPEG，检查 240×240 和 FF D8 / FF D9。 |
| `ERR HCA1` | 魔数、flags、总长、帧数、帧块长度或任一帧 JPEG 不合法。 | 后端按第 4 节重新封包，核对小端整数与每帧长度，再整文件重传。 |
| `ERR DECODE` | END 首帧实际解码失败。 | 停止自动重试；重新转码素材。媒体可能已落盘，必要时 CLEAR 后重传。 |
| `ERR TIMEOUT` | 接收状态下 millis 与 lastRx 的差超过 15000 ms。 | 停止当前任务并清理队列，重新 START；计时边界见第 5.3 节。 |
| `ERR QUEUE` | BLE 控制队列 8 个槽位已满，命令未能入队。 | 串行命令，停止突发提交；清理本次任务后重新握手。 |

固件不带事务 ID，前端应始终只保留一个等待中的控制请求。GATT 写入成功只表示该次写入完成，前端还要等待对应的 READY 或 OK。收到 ERR 后，前端应停止本次发送并清理本地等待器，再按表中动作恢复。

设备在运行期解码失败时会把 paused 设为 true，不会主动发送 BLE 错误通知。前端应通过 INFO 发现异常暂停，再重新转码或重新发送媒体。END 的首帧解码错误仍通过 CONTROL 回复 ERR DECODE。

### 3.4 主从指令控制约定（类比 RS-485）

前端承担主站角色，主动发送控制命令；设备承担从站角色，执行后返回 READY、OK、ERR 或 INFO。前端同一时间只发起一个控制请求，并等待对应回复。PROG 属于设备在媒体传输中的主动进度通知，前端应单独解析。

BLE 使用点对点连接识别设备，当前协议无需 RS-485 多站地址字段。后续扩展自定义控制命令时，应沿用大写命令、空格参数和成功或错误回复约定。新增命令必须同步参数范围、执行完成条件及接收态是否允许执行。

现有控制交互可以直接按下面的顺序实现。每行中的箭头用于标注方向，不属于线上报文。BLE 控制写入省略换行，设备回复仍以 LF 结束。

```text
前端 → CFG RGB FF4400
设备 → OK RGB FF4400\n
前端 → CFG BL 80
设备 → OK BL 80\n
前端 → INFO
设备 → {完整 INFO JSON}\n
```

自定义扩展可采用 `CFG AUX <value>` 这样的命令形式，但当前固件未实现该命令，发送会返回 ERR COMMAND。未来实现时，例如约定 value 为 0..100、完成后回复 `OK AUX <value>`，并明确定义非法参数和接收态回复。前后端必须在设备支持该扩展后才能启用对应控制项。

## 4 静图与动图（HCA1）编码及后端打包约定

### 4.1 静图规格与画面适配

表 4-1 JPEG 交付规格

| 项目 | 后端交付要求 |
| --- | --- |
| 尺寸 | 统一输出 240×240；固件实际允许宽高各为 1..240，不做自动缩放与居中。 |
| 编码 | 必须 Baseline JPEG；严禁 Progressive 渐进式 JPEG，TJpg_Decoder 不支持该编码。 |
| 头与尾 | 文件起始 FF D8，文件末尾 FF D9；JPEG 后不能再附加字节。 |
| 长度 | 完整静图最多 131,072 B，推荐 20～50 KB；推荐值不是固件下限。 |
| 起点 | 固件从屏幕坐标 0,0 解码显示；后端负责把画面适配进 240×240。 |

- **Cover**：后端按较大缩放比例覆盖 240×240 画布，再居中裁切超出部分。内容会铺满屏幕，但原图边缘可能被裁掉。
- **Contain**：后端按较小缩放比例放进 240×240 黑底画布，再居中绘制。完整内容保留，剩余区域形成黑边。
- **镜像**：设备默认 `ROT 4` 已包含棱镜镜像。后端或前端若再水平镜像，会叠加到设备方向设置，联调应使用带文字的非对称素材确认。

### 4.2 HCA1 文件头与帧块

HCA1 是完整文件容器，设备不会直接解析 GIF 或视频。后端应先生成所有 Baseline JPEG 帧，再计算总文件长度并封包。所有整数都采用小端序，整个文件最多 1,048,576 B，帧数为 1..120。

表 4-2 HCA1 固定文件头，12 B

| 字节偏移 | 长度 | 类型与字段 | 约束 |
| --- | --- | --- | --- |
| 0..3 | 4 B | ASCII 魔数 | 恰好 HCA1，即 48 43 41 31。 |
| 4..5 | 2 B | uint16 frame_count | 1..120，小端。 |
| 6..7 | 2 B | uint16 flags | 必须为 0。 |
| 8..11 | 4 B | uint32 total_size | 等于整个文件字节数，含文件头与全部帧块。 |

表 4-3 每个帧块，偏移相对该帧块起点

| 字节偏移 | 长度 | 类型与字段 | 约束 |
| --- | --- | --- | --- |
| 0..1 | 2 B | uint16 delay_ms | 帧延时毫秒数；设备把小于 30 的值钳位为 30。建议后端写入 30..65535。 |
| 2..5 | 4 B | uint32 jpeg_len | 紧随其后的 JPEG 字节长度。 |
| 6 起 | jpeg_len B | JPEG 原始数据 | 每帧满足表 4-1 编码、头尾与尺寸要求；大小由容器总上限约束。 |

后端把第一个帧块紧接在偏移 12 处，后续帧块连续追加。文件末尾不能带填充字节，遍历 frame_count 个帧块后必须恰好到达 total_size。总长公式为 `12 + Σ(6 + jpeg_len[i])`。

设备按帧索引循环播放，延时是调度帧起点的间隔，解码耗时计入间隔。现实现切换到帧 i 时，用帧 i 的 delay 安排下一次切换。后端应保留逐帧延时，帧数与文件大小都超限时优先抽帧或降低质量。


以下 Python 示例只负责封包，输入的帧必须已经按表 4-1 转码。函数返回完整 HCA1 二进制，可直接计算 CRC32 并交给前端。单帧 JPEG 不额外套传输命令头。

```python
import struct

def pack_hca1(frames):
    # frames: [(delay_ms, baseline_jpeg_bytes), ...]
    if not 1 <= len(frames) <= 120:
        raise ValueError("frame_count")
    body = bytearray()
    for delay_ms, jpeg in frames:
        delay_ms = min(65535, max(30, round(delay_ms)))
        body += struct.pack("<HI", delay_ms, len(jpeg))
        body += jpeg
    total_size = 12 + len(body)
    if total_size > 1048576:
        raise ValueError("total_size")
    return struct.pack("<4sHHI", b"HCA1", len(frames), 0,
                       total_size) + body
```

### 4.3 IEEE CRC32 与跨语言对齐

固件使用 IEEE 802.3 CRC32，反射多项式为 `0xEDB88320`。算法初值与最终异或值均为 `0xFFFFFFFF`。后端必须对完整 JPEG 或 HCA1 的原始字节计算，不能对 Base64、JSON 或十六进制字符串计算。

**对表向量**：ASCII `123456789` 的 CRC32 必须为 `cbf43926`。前端把结果写成 8 位十六进制字符串传入 START，保留前导零。CRC 字段是文本数字，不采用二进制小端传输。

表 4-4 跨语言 CRC32 方法

| 平台 | 对齐方法 |
| --- | --- |
| Python | `zlib.crc32(payload) & 0xffffffff`，格式化为 8 位十六进制。 |
| JavaScript / Node | 使用下方 JavaScript 反射算法；最后 `>>> 0` 转为无符号 32 位，再补足 8 位。 |
| Java / Android | `java.util.zip.CRC32`，update 原始 byte 数组，getValue 返回无符号结果的 long 表示。 |
| Swift / iOS | 使用下方 Swift 反射算法；也可用 zlib 的 crc32，先按其 API 初始化，再更新原始字节。 |

```python
import zlib
crc32_hex = f"{zlib.crc32(payload) & 0xffffffff:08x}"
assert f"{zlib.crc32(b'123456789'):08x}" == "cbf43926"
```

```javascript
function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++)
      crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return (crc ^ 0xffffffff) >>> 0;
}
const crc32Hex = crc32(payload).toString(16).padStart(8, '0');
```

```java
CRC32 crc = new CRC32(); // java.util.zip.CRC32
crc.update(payload);
String crc32Hex = String.format(Locale.ROOT, "%08x", crc.getValue());
```

```swift
import Foundation
func crc32(_ bytes: Data) -> UInt32 {
    var crc: UInt32 = 0xffffffff
    for byte in bytes {
        crc ^= UInt32(byte)
        for _ in 0..<8 {
            crc = (crc >> 1) ^ ((crc & 1) != 0 ? 0xedb88320 : 0)
        }
    }
    return crc ^ 0xffffffff
}
let crc32Hex = String(format: "%08x", crc32(payload))
```

### 4.4 推荐后端 API 契约

以下字段是供队友实现的后端建议契约，不是设备现有 HTTP 接口。后端通过 URL 或二进制响应交付完整媒体，前端下载后核对长度和 CRC32。前端只能向设备发送实际文件字节，不能发送 JSON、URL 或 Base64 文本。

```json
{
  "media_type": "hca1",
  "byte_length": 48663,
  "crc32_hex": "79d179a2",
  "frame_count": 8,
  "payload_url": "https://assets.example.com/media/demo.hca"
}
```

表 4-5 建议 API 字段

| 字段 | 约定 |
| --- | --- |
| media_type | jpeg 使用 START；hca1 使用 START_ANIM。 |
| byte_length | 完整二进制长度；必须与下载结果及 HCA1 total_size 一致。 |
| crc32_hex | 完整二进制的 IEEE CRC32，8 位十六进制，无 0x 前缀。 |
| frame_count | jpeg 为 1；hca1 与文件头一致，范围 1..120。 |
| payload_url | 返回原始二进制的可下载地址；也可省略 URL，直接交付二进制流及相同元数据。 |

## 5 端到端传输时序、流控与异常恢复

### 5.1 BLE 高速与稳妥发送流程

1. **准备文件**：前端从后端取得完整媒体和元数据。前端核对长度、CRC32、类型及容量，完成连接、MTU 协商和 CONTROL Notify 订阅。
2. **验证回复**：前端发送不带换行的 INFO，等待完整 JSON 行。前端确认解析成功，再串行发送 START 或 START_ANIM。
3. **等待 READY**：前端等待 `READY <chunk>`，再确定 DATA 单包上限。前端为本次传输清零累计 PROG 字节数，并固定选择高速或稳妥模式。
4. **发送与流控**：高速模式使用 Write Without Response，每发送 8192 B 等待对应 PROG。稳妥模式使用 Write With Response，等待每次 DATA 写入完成后再发下一包。两种模式都必须监听 ERR 并停止失败的传输。
5. **提交结果**：高速模式必须收到 `PROG <total> <total>` 后才发送 END。稳妥模式在全部 DATA 写入操作完成后发送 END。前端等待 END 的 OK 或 ERR，再查询 INFO；建议为 END 设置 45 秒等待期限。

表 5-1 BLE 两种写入方式

| 项目 | Write With Response | Write Without Response |
| --- | --- | --- |
| 当前支持 | CONTROL 和 DATA 均支持；移动端稳妥模式使用。 | 仅 DATA 提供 WRITE_NR；移动端高速模式使用，CONTROL 仍要有响应写入。 |
| 前端节奏 | 每包等 GATT 完成回调后再发下一包。 | 等平台允许发送，再顺序写入；每 8192 B 停等一次 PROG。 |
| 应用层进度 | 监听 PROG 和 ERR；每包没有额外应用层确认。 | 按累计字节数等待 PROG；固件不提供单包重传。 |
| END 前提 | 所有 DATA 写入操作已完成且未出现 ERR。 | 等 `PROG <total> <total>`，确认设备收到全部字节后再发 END。 |

高速模式先令 `nextAck = min(total, 8192)`，每包长度不超过 READY 和本窗口剩余长度。窗口尾包必须截到准确边界，收到 `got >= nextAck` 后，再令 `nextAck = min(total, nextAck + 8192)`。最后不足 8192 B 的窗口，以 total 为边界。

固件按距上次 PROG 的实际字节差触发下一次报告。若前端跨过窗口尾部多发一包，设备报告点也可能偏移，下一次按固定累计门限停等就可能死锁。因此前端必须缩短窗口尾包，不让完整包跨过窗口边界。

前端必须在解析 PROG 时持续更新本次传输的累计 `bleAckBytes`，并核对回复 total 等于文件长度。等待窗口时，若已有 `bleAckBytes >= nextAck`，立即继续；否则挂等待器，收到满足条件的 PROG 后唤醒。每个窗口建议等待 15 秒，累计方式也能处理回执先于等待器到达的情况。

PROG 表示设备已把这些字节复制到 PSRAM，窗口等待限制尚未确认的数据量。最后一次 PROG 确认全部 DATA 已到达后再发 END，可避免 CONTROL 先执行而 DATA 仍在途中。文件长度与 CRC32 校验负责发现缺字节或内容损坏，失败时整文件重传。

移动端应根据 DATA 特征属性与平台 API 判断是否支持无响应写入。平台不支持时，可改用有响应写入并保留 8 KB PROG 窗口；主动选择稳妥模式时，则采用逐包有响应写入。两种方式都使用同一 START、READY 和 END 协议。

- **Android 写入**：高速模式使用 `WRITE_TYPE_NO_RESPONSE`，稳妥模式和 CONTROL 使用 `WRITE_TYPE_DEFAULT`。前端按 Android GATT API 的提交结果与回调节流，不能并发提交 GATT 操作。无响应写入的提交或回调成功，不替代设备的 PROG。
- **iOS 写入**：高速模式使用 `.withoutResponse`，稳妥模式和 CONTROL 使用 `.withResponse`。无响应模式按 `canSendWriteWithoutResponse` 判断是否可继续发送，不可发送时等待 `peripheralIsReady(toSendWriteWithoutResponse:)`。前端仍须在每个 8 KB 窗口等待 PROG，不能等待有响应写入专用的完成回调。

### 5.2 取消与断连

- **主动取消**：前端停止排队新的 DATA 写入，清理或排空本地待发队列，再发送 ABORT 并等待 OK ABORT。前端收到 ERR 后也应停止本次数据发送，再进行清理。
- **BLE 断开**：固件关闭 BLE 接收入口，并在主循环中中止当前 BLE 上传。设备随后重新广播，前端重连后必须重新 START，不能从中间偏移续传。

ABORT 保留此前已经显示和保存的媒体。CLEAR 会删除保存媒体，前端应把它用于明确的清空操作。上传失败的恢复应优先使用 ABORT，避免误删用户正在播放的内容。

### 5.3 超时与重启恢复

固件在接收态检查 `millis() - lastRx > 15000`，超出后返回 ERR TIMEOUT 并释放上传缓冲。前端应自行设置 READY、PROG 和 END 的等待期限。超时后停止写入并清理本次传输，不能继续沿用旧偏移。

**BLE 计时边界**：设备只要 got 不等于上次 PROG 计数，就会在主循环刷新 lastRx。若已收一部分数据但还未达到下一个 8 KB 报告门限，停发后超时可能一直不触发。前端应使用自己的超时和 ABORT，不能只依赖设备的 15 秒计时。

- **媒体恢复**：设备重启后优先加载 `/ble_anim.hca`，不存在时再加载 `/ble_img.jpg`。设备成功保存新类型后会删除另一类型文件，正常情况下只保留最新媒体。
- **配置恢复**：设备从 NVS 的 ble-studio 命名空间读取 rot 和 bl。旋转与背光持久保存，RGB 和 paused 不保存，开机 RGB 回到 002020。
- **替换中断恢复**：设备保存时使用临时文件和前版文件。重启时若满足前版恢复条件，会先恢复旧文件，再清理中间文件并解析媒体。

### 5.4 传输与恢复时的显示行为

- **播放让出接收时间**：接收期间设备暂停旧动图自动换帧，主循环用 yield 让出执行时间。接收结束、取消、超时或 BLE 断开后，设备自动恢复原有播放状态；用户此前手动 PAUSE 的动图仍保持暂停。
- **保留 RGB 选择**：START 成功后设备显示蓝色 000050，传输完成或中止后恢复用户最近一次 CFG RGB 设置。接收期间的 CFG RGB 会更新待恢复颜色，状态灯仍保持蓝色。RGB 不持久保存，重启后回到 002020。
- **真实解码日志**：开机恢复调用 drawFrame 后检查返回值，并输出 `RESTORE ... decode=OK` 或 `decode=FAIL`。实际解码失败会另有 ERR DECODE 日志，设备同时暂停播放。

## 6 对接验收清单

### 6.1 五步快速冒烟

1. **准备与连接**：后端先验证 CRC 对表向量。移动端按第 2 节建立 BLE 连接，完成 CONTROL Notify 订阅，再查询 INFO。前端确认回复拆行和 JSON 解析正常后才上传媒体。
2. **静图发送**：后端提供带文字的非对称 JPEG。前端核对 READY、PROG、OK IMAGE，以及屏幕方向和颜色。前端先设置 RGB，再确认传输完成后保留该颜色。
3. **动图发送**：后端提供合法 HCA1，前端核对完整文件 CRC 后发送。前端确认 OK ANIM、frames 与 bytes，间隔查询 INFO，检查 rendered 增加和 PAUSE/RESUME 生效。
4. **异常恢复**：前端分别试错 CRC、非法 HCA1、主动 ABORT 和重复 START。前端记录 ERR、清理动作及下一次合法文件是否成功，BLE 同时测试断连后重传。
5. **重启验收**：前端设置 ROT 和 BL，完成媒体保存后硬复位设备。前端重新连接并查询 INFO，确认媒体、帧数、旋转和背光恢复，再验证真实 GIF 或视频的后端转码链路。

### 6.2 跨平台与异常验收

前后端应在各自目标平台完成下表测试，并保存命令与完整回复。BLE 耗时从发送 START 到收到 END 的 OK，包含落盘与首帧解码。另记录首包 DATA 到最终 PROG 的耗时，用于区分无线传输与保存耗时。

| 验证项目 | 关键操作 | 完成判断 |
| --- | --- | --- |
| Android / iOS BLE 握手 | 服务扫描、MTU 或平台写入长度、Notify 订阅与拆片。 | INFO 完整，单包长度遵守 READY 和平台上限。 |
| BLE 高速模式 | 发送超过两个 8 KB 窗口的文件，同时测试不足窗口和整窗口尾部。 | 每窗口收到满足累计字节数的 PROG，最终 PROG 在 END 之前。 |
| BLE 回执时序 | 分别让 PROG 提前于等待器、晚于等待器到达。 | 两种时序都继续传输，没有窗口死锁。 |
| BLE 稳妥与回退 | 主动选逐包确认，再测试无响应写入不支持时的回退。 | 使用有响应写入，最终收到正确 OK。 |
| 静图与 HCA1 | 分别发送合法 JPEG 与多帧动图，核对 CRC、mode、frames 和 bytes。 | OK 的 crc 为 PASS，decode 为 OK，INFO 与文件一致。 |
| 播放与 RGB | 设置 RGB，上传旧动图期间查询 INFO，再完成或取消传输。 | 接收期间旧动图停止自动换帧，退出接收后 RGB 恢复，播放按 paused 状态继续。 |
| 异常与断连 | 错 CRC、非法 HCA1、ABORT、重复 START、BLE 断开并重连。 | 收到约定错误或取消回复，重新 START 后完整文件可成功提交。 |
| 重启恢复 | 保存动图、ROT 和 BL 后重启。 | 恢复媒体与配置，恢复日志如实报告解码结果，rendered 持续增加。 |
| 后端真实素材 | GIF、视频或多图转为 Baseline JPEG / HCA1。 | 逐帧内容与延时可解析，总长、帧数和 CRC 一致。 |
