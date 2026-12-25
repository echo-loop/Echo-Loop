---
name: android-self-test
description: 在 Android 设备上自测 Echo Loop。用户要求安卓自测、真机验证，或改动了录音、跟读、复述、播放后需要在设备上确认时使用。
---

# Android 自测

## 1. 先跑现成流程

```bash
adb devices -l
scripts/test_maestro_android.sh --device <序列号>             # 构建、安装并运行 maestro/practice
scripts/test_maestro_android.sh --device <序列号> --no-build  # 代码没变时复用已有的包
```

前提：设备已解锁，dev 包已登录。连接多台设备时，只用用户指定的那台。

优先用专用模拟器 `echo_loop_e2e`（Android 34，arm64），不占用用户的手机：

```bash
"$ANDROID_HOME/emulator/emulator" -avd echo_loop_e2e -no-boot-anim -port 5580 -dns-server <本机 IPv4 DNS>
adb -s emulator-5580 shell svc wifi disable
```

- 只在后台任务里启动；不需要看画面时加 `-no-window`。
- 状态栏 Wi-Fi 带感叹号、请求报 `connectionError` 时，是模拟器 Wi-Fi 没有 IPv4 路由，关掉 Wi-Fi 走移动网络即可。
- 登录由用户在模拟器窗口里完成。

## 2. 失败时再看细节

产物在 `~/.maestro/tests/<时间>/<flow>/`，按顺序看，够用就停：

1. 终端里第一条 FAILED 的步骤。
2. `screenshots/` 里该步骤的截图。
3. `logs/device-logcat.txt`，用 grep 过滤，不要整份读取：
   - 录音：`SpeechRec|RetellRec|RecordingDiag|SileroVad`
   - 播放与音频中断：`MediaEngine|MediaAudioFocus|PlaybackSession`
   - 请求失败：`❌|状态码`
   - 崩溃：`AndroidRuntime|FATAL|Unhandled`

## 3. 没有流程覆盖的改动

用 Maestro MCP 走一遍，走通后写成 `maestro/` 下的 flow。编写要点：

- 先查界面层级，不要靠截图猜坐标；优先用 `id`，没有时给组件加 `Semantics(identifier:)`。
- Flutter 会把相邻文字合并成一个节点，文字匹配写成 `'[\s\S]*(中文|English)[\s\S]*'`。
- 自动模式下评分结果只停留几秒，录音停止后立即等待 `recording-badge`，中间不要插入其他等待。
- 复用 `maestro/shared/open_example_plan.yaml` 进入示例素材。

## 限制

- 不要加 `--allow-clear-data`，除非用户明确同意清空该设备上的 App 数据。专用模拟器上也会清掉登录状态，之后要请用户重新登录。
- 流程会给登录账号增加少量学习时长，汇报时说明。
- 流程不发出人声，只验证录音保留与失败提示；评分成功、来电、拔耳机需人工验证，未测的如实列出。
