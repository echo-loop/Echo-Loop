# Silero VAD 与实时 ASR 音频管线

## 目标与边界

跟读和复述使用 `flutter_onnxruntime` 1.10.0 运行本地 Silero VAD v6.3 ONNX 模型。项目继续使用现有原生录音器、共享 PCM 缓冲、实时 ASR FIFO 和 Provider 协议；VAD 只负责逐帧推理、语音活动状态和向现有录音事件适配。录音停止阈值及自动停止策略由原控制器维护。

## 音频合同

- 录音、VAD 和 ASR 共用 PCM S16LE、16 kHz、单声道，数据速率 32,000 bytes/s。
- Silero 每次接收 512 samples / 1024 bytes / 32 ms。PCM16LE 样本按 `sample / 32768.0` 转为 Float32。
- 流式模型输入为 `[1, 576]`：上一帧上下文 64 samples + 当前帧 512 samples；状态输入/输出为 `[2, 1, 128]`；`sr` 为 Int64 16000；每帧更新 `stateN` 和 64-sample context。
- 模型接口在 session 初始化时校验，输入名必须为 `input/state/sr`，输出名必须为 `output/stateN`。一次推理完成后释放该次创建的输入和输出 tensor。
- 模型每个录音 session 初始化一次、逐帧串行推理。新录音开始时重置 state/context，结束时关闭 session。

## 模型与运行时

- 模型固定为 Silero VAD 官方 v6.3 `silero_vad.onnx`，文件保存在 `assets/models/silero_vad_v6.onnx`，MIT License 一并保留在同目录。
- 模型 SHA-256：`f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31`。
- 使用 [`flutter_onnxruntime`](https://pub.dev/packages/flutter_onnxruntime) 提供的 ONNX Runtime，不再依赖 `vad` 包或项目自有 ONNX Runtime CocoaPods。iOS/macOS 由插件 Swift Package Manager 集成；构建环境须启用 Flutter Swift Package Manager 支持。项目 iOS/macOS 最低部署版本分别为 iOS 16、macOS 14，与插件要求一致。
- 模型来源为 [Silero VAD v6.3 官方版本](https://github.com/snakers4/silero-vad/tree/v6.3/src/silero_vad/data)。
- 模型作为 Flutter asset 打包，无运行时下载，不依赖 `download.onnxruntime.ai`。

## VAD 状态机

- 双阈值：开始阈值 `0.5`，持续语音阈值 `0.35`。
- 默认最短人声 96 ms（3 帧），候选语音取消静音阈值 256 ms（8 帧），已确认语音段结束静音阈值 1.024 s（32 帧）；配置时向上取整到 32 ms 帧。录音控制器原有的自动停止门槛、最长录音时间和手动停止行为不变。
- `idle` 时每帧写入 32 帧 / 1024 ms 前置环形缓存；候选片段内概率达到正向阈值的帧数累计到最短人声帧数后，将前置缓存按顺序转入待发队列并发出 `speechStarted`。中间概率和低概率帧不清除人声计数；低于负向阈值的帧累计到 8 帧时，未确认的候选片段作废并重置计数。
- `speaking` 时每帧都加入待发队列；低于负向阈值的帧累计到 32 帧后回到 `idle`，因此会将约 1.024 s 的语音尾部静音交给 ASR。中间概率帧不增加静音计数，也不清除已有静音计数；只有达到正向阈值才清零静音计数。帧间短静音完整保留，分段结束后的音频只进入前置缓存。
- 推理等待队列最多保存 256 帧（约 8.2 秒）；设备推理持续落后时显式报错并结束本次录音，避免无界占用内存。
- `silenceProgress` 继续沿用原有报告规则：概率达到负向阈值时归零，低于负向阈值时按帧累计，并跨越 VAD 分段状态报告给现有控制器。它与分段状态机的静音计数分开，维持既有静音自动停止时机。

## 实时 ASR 与缓冲

- `preRollBuffer` 是 32 帧固定环形缓冲，`pendingAudioBuffer` 是有容量上限的 FIFO。`SpeechAudioFrame` 只封装一次，缓存之间传递同一 PCM 字节引用。VAD 管线在识别语音时通过此 FIFO 按序交付音频帧；交付后，`RealtimeAsrCaptureSession` 持有尚未发送的帧，直到 WebSocket 就绪后发送。VAD 缓冲区负责语音筛选和交接，ASR 会话队列负责连接等待与发送。
- 录音与临时 Token / WebSocket 初始化并行。连接未就绪时实时 ASR 发送队列积累；连接就绪后按 FIFO 发送。VAD 与连接状态互不依赖。
- 保留既有队列容量、连接超时、Provider 失败、finalize 与录音停止流程。本次 VAD 替换不更改录音停止触发条件。

## 生命周期、日志与错误

- 推理 session 由 `SpeechVadPipeline` 持有；停止、取消或销毁时先等待排队推理完成，再释放 session 和清理缓存。
- 初始化时记录实际阈值、帧长、pre-roll 和推理队列配置；录音期间只记录首批 PCM、首帧推理结果、候选开始/取消、语音确认及交付 ASR 的 pre-roll 字节数、语音段结束等状态转移，不逐帧打印，也不记录音频内容。会话结束时汇总处理帧数、三类概率帧数、取消候选数和确认语音段数。
- 初始化、推理、缓冲区容量或队列溢出等错误记录失败原因和关键上下文；初始化/推理异常附带精简堆栈，错误同时通过现有事件送入录音控制器。
- 初始化或推理失败通过现有 `error` 事件进入录音控制器；不将失败伪装成静音或成功。

## 验证

- `test/services/speech_vad_pipeline_test.dart` 覆盖阈值/时长帧数、候选语音累计确认及超时、跨中间概率累计静音、正向阈值清零、短段音频完整保留、长静音过滤、前置缓存淘汰、帧引用传递及关键日志。
- `integration_test/silero_vad_state_machine_test.dart` 在 Flutter 集成测试环境中验证候选语音与静音累计规则及 ASR 音频交付边界。
- `integration_test/silero_vad_runtime_test.dart` 在真实平台运行本地 v6.3 模型，连续执行 64 帧并检查概率范围、递归状态及耗时分布。
- `integration_test/realtime_asr_transport_test.dart` 与控制器回归测试覆盖现有 FIFO、Provider 和停止行为。
- iOS/macOS 编译覆盖 Apple SPM 依赖解析；真机推理仍须在可用 iPhone 上执行，集成测试记录的耗时应在目标设备上确认持续低于 32 ms/帧。

## 当前验证记录（2026-12-06）

- `test/services/speech_vad_pipeline_test.dart` 与 `test/services/realtime_asr_capture_session_test.dart` 通过。
- 录音控制器回归和 VAD/ASR 服务测试共 57 项通过；覆盖推理积压队列上限和错误事件。
- 全量 `flutter test --no-pub` 通过：6432 项通过、9 项跳过；最终队列错误处理调整后，相关 57 项再次通过。
- `integration_test/realtime_asr_transport_test.dart` Android 真机 6 项通过。
- Android SM A065F（Android 14）上，真实 v6.3 模型 64 帧连续推理及 reset 后概率序列复现通过。复测 `intraOpNumThreads=2` 平均 16.5 ms、p95 19.7 ms，低于 32 ms 帧间隔；默认使用 2 线程。
- Android `prodDebug` APK 由两个设备集成测试成功编译并安装。iOS/macOS `pod install` 后，Pod lock 不再包含 `vad` 或 ONNX Runtime。Xcode SPM 解析已生成 package pins，但本机 macOS 构建卡在系统 Keychain `SecItemCopyMatching` 等待，尚未验证 Apple 原生编译或 macOS 模型推理。当前未连接 iPhone。
- 2026-12-06 状态机采用候选片段内累计正向帧和跨中间概率帧累计静音；只有正向概率清零静音帧数，8 个低概率帧会结束语音段或丢弃未确认候选。控制器使用的 `silenceProgress` 阈值未变。VAD 单元测试 10 项通过（含关键日志断言），录音控制器与 ASR 缓冲回归测试 52 项通过；Android `prod` 状态机集成测试 1 项通过，覆盖完整管线状态转换、日志与音频帧交付。Android 真 Silero 模型集成测试再次通过：64 帧推理与 reset 复现通过，2 线程平均 16.6 ms、p95 24.1 ms。相关 Dart 静态分析无问题。
- 2026-12-06 复述尾部静音由 8 帧（256 ms）增加至 32 帧（1.024 s）；候选语音取消阈值仍为 8 帧，控制器的自动停止阈值保持不变。
