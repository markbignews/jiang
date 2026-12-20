# 讲奖 · 安卓版

Kotlin + Jetpack Compose，功能照 `../ios` 写。**代码写好了，但还没有编译过，也没在手机上跑过。** 第一次编译多半要修几处小错。

## 编译

要 JDK 17 以上和 Android SDK 36，手机要 Android 12 以上。

用 Android Studio 直接打开 `android/` 最省事。用命令行的话，仓库里没放 wrapper 的 jar，先装 Gradle 8.14.3 生成一次：

```sh
gradle wrapper --gradle-version 8.14.3
./gradlew testDebugUnitTest
./gradlew installDebug
```

先跑 `testDebugUnitTest`：笔触、奖章、飞行路线、彩纸、奖牌文件都和 iOS 用同一份标准答案，不需要手机。

## 后端

- 调试版连 `http://localhost:8000`。手机插上电脑后运行 `adb reverse tcp:8000 tcp:8000`。
- 换地址：`-PjiangServer=https://你的地址`。正式版不填就没有后端，而且只收 https。
- 没有后端也能用：在「设置 → 模型」里给语音和分析各填一个 Key，再打开「演示」。

## 和 iOS 不一样的地方

- 语音识别只走接口（自己的 Key 或后端），没有「手机识别」。
- 配对用系统自带的选择框（CompanionDeviceManager）。奖牌固件不用改。

## 代码在哪

| 位置 | 内容 |
|---|---|
| `core/` | 不碰界面的部分：画稿、飞行、日记、接口、模型、奖牌文件 |
| `Diary.kt` | 主状态，界面都读它 |
| `MedalLink.kt` `Microphone.kt` `Vault.kt` | 蓝牙、录音、加密存 Key |
| `ui/` | 页面和手绘控件 |

提示词在 `core/Models.kt`，和 `ios/JiangCore/…/Models.swift`、`server/src/words.rs` 是同一份，要改就三处一起改。

## 编译通过后，要在真机上看的

1. 按住话筒：按下马上下沉并震动，松手弹起；快速点一下会提示「再按久一点」。
2. 说完一句：出字 → 概括 → 停 4 秒 → 折成飞机飞走。点「改」会自动弹出键盘。
3. 开「演示」，8 秒后飞机回来，收下时有奖章翻转和彩纸。
4. 配对奖牌、放奖章、走远再回来、配两块时选择。
5. 深色模式、「存成图片」、系统里关掉动画后的样子。
