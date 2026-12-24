import AVFoundation
import Darwin
import Flutter
import NaturalLanguage
@_spi(PostHogInternal) import PostHog
import StoreKit
import UIKit
import UserNotifications

private let autoAlignTargetSampleRate = 1000.0

/// NLEmbedding 文本 embedding 桥接，提供句子级 embedding 向量计算。
private final class IOSTextEmbeddingHandler: NSObject {
  private let methodChannel: FlutterMethodChannel

  init(binaryMessenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(
      name: "top.echo-loop/text_embedding",
      binaryMessenger: binaryMessenger
    )
    super.init()
    methodChannel.setMethodCallHandler(handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "embed":
      guard #available(iOS 14.0, *) else {
        result(FlutterError(
          code: "notAvailable",
          message: "Sentence embedding requires iOS 14.0 or newer",
          details: nil
        ))
        return
      }
      guard let args = call.arguments as? [String: Any],
            let text = args["text"] as? String
      else {
        result(FlutterError(
          code: "invalidArguments",
          message: "Missing 'text' parameter",
          details: nil
        ))
        return
      }
      guard let embedding = NLEmbedding.sentenceEmbedding(for: .english) else {
        result(FlutterError(
          code: "notAvailable",
          message: "Sentence embedding model is not available",
          details: nil
        ))
        return
      }
      guard let vector = embedding.vector(for: text) else {
        result(FlutterError(
          code: "embeddingFailed",
          message: "Failed to compute embedding for the given text",
          details: nil
        ))
        return
      }
      result(vector)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// Apple 原生音频解码桥接，为 Flutter 字幕自动校准提供低采样率 PCM 数据。
private struct IOSAudioDecodeError: Error {
  let code: String
  let message: String
  let details: Any?

  func asFlutterError() -> FlutterError {
    FlutterError(code: code, message: message, details: details)
  }
}

private final class IOSAudioDecodeHandler: NSObject {
  private let methodChannel: FlutterMethodChannel

  init(binaryMessenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(
      name: "top.echo-loop/audio_decode",
      binaryMessenger: binaryMessenger
    )
    super.init()
    methodChannel.setMethodCallHandler(handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "decode":
      guard let args = call.arguments as? [String: Any],
            let audioPath = args["audioPath"] as? String,
            !audioPath.isEmpty
      else {
        result(FlutterError(
          code: "invalidArguments",
          message: "Missing 'audioPath' parameter",
          details: nil
        ))
        return
      }

      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let payload = try self.decodeAudio(atPath: audioPath)
          DispatchQueue.main.async {
            result(payload)
          }
        } catch let error as IOSAudioDecodeError {
          DispatchQueue.main.async {
            result(error.asFlutterError())
          }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(
              code: "decodeFailed",
              message: error.localizedDescription,
              details: nil
            ))
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func decodeAudio(atPath audioPath: String) throws -> [String: Any] {
    let fileURL = URL(fileURLWithPath: audioPath)
    guard FileManager.default.fileExists(atPath: fileURL.path) else {
      throw IOSAudioDecodeError(
        code: "fileNotFound",
        message: "Audio file does not exist",
        details: audioPath
      )
    }

    let asset = AVURLAsset(url: fileURL)
    guard let track = asset.tracks(withMediaType: .audio).first else {
      throw IOSAudioDecodeError(
        code: "notAvailable",
        message: "Audio asset has no readable audio track",
        details: nil
      )
    }

    let reader = try AVAssetReader(asset: asset)
    let outputSettings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVLinearPCMIsFloatKey: true,
      AVLinearPCMBitDepthKey: 32,
      AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false
    ]
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: outputSettings
    )
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else {
      throw IOSAudioDecodeError(
        code: "notAvailable",
        message: "Failed to attach audio track output",
        details: nil
      )
    }
    reader.add(output)
    guard reader.startReading() else {
      throw IOSAudioDecodeError(
        code: "decodeFailed",
        message: reader.error?.localizedDescription ?? "Failed to start asset reader",
        details: nil
      )
    }

    guard let formatDescription = track.formatDescriptions.first else {
      throw IOSAudioDecodeError(
        code: "notAvailable",
        message: "Audio track missing format description",
        details: nil
      )
    }
    guard let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(
      formatDescription as! CMAudioFormatDescription
    ) else {
      throw IOSAudioDecodeError(
        code: "notAvailable",
        message: "Failed to read audio stream description",
        details: nil
      )
    }

    let inputSampleRate = streamDescription.pointee.mSampleRate
    let channelCount = Int(streamDescription.pointee.mChannelsPerFrame)
    guard channelCount > 0 else {
      throw IOSAudioDecodeError(
        code: "notAvailable",
        message: "Audio file has no channels",
        details: nil
      )
    }

    var outputSamples = [Float]()
    let estimatedFrames = max(
      0,
      Int(CMTimeGetSeconds(asset.duration) * inputSampleRate)
    )
    let estimatedOutputSamples = max(
      1,
      Int(Double(estimatedFrames) * autoAlignTargetSampleRate / inputSampleRate)
    )
    outputSamples.reserveCapacity(estimatedOutputSamples)

    let resampleRatio = inputSampleRate / autoAlignTargetSampleRate
    var nextOutputSourceFrame = 0.0
    var processedSourceFrames = 0.0

    while true {
      guard let sampleBuffer = output.copyNextSampleBuffer() else {
        break
      }

      guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
        CMSampleBufferInvalidate(sampleBuffer)
        throw IOSAudioDecodeError(
          code: "decodeFailed",
          message: "Decoded sample buffer missing block buffer",
          details: nil
        )
      }

      let blockLength = CMBlockBufferGetDataLength(blockBuffer)
      var bytes = [UInt8](repeating: 0, count: blockLength)
      let copyStatus = CMBlockBufferCopyDataBytes(
        blockBuffer,
        atOffset: 0,
        dataLength: blockLength,
        destination: &bytes
      )
      if copyStatus != noErr {
        CMSampleBufferInvalidate(sampleBuffer)
        throw IOSAudioDecodeError(
          code: "decodeFailed",
          message: "Failed to copy decoded PCM bytes: \(copyStatus)",
          details: nil
        )
      }

      let frameLength = blockLength / (MemoryLayout<Float>.size * channelCount)
      let chunkStartFrame = processedSourceFrames
      let chunkEndFrame = chunkStartFrame + Double(frameLength)

      bytes.withUnsafeBytes { rawBuffer in
        let samples = rawBuffer.bindMemory(to: Float.self)
        while nextOutputSourceFrame < chunkEndFrame {
          let localFrame = min(
            max(0, Int(nextOutputSourceFrame - chunkStartFrame)),
            frameLength - 1
          )
          let frameOffset = localFrame * channelCount
          var mixed = 0.0 as Float
          for channel in 0..<channelCount {
            mixed += samples[frameOffset + channel]
          }
          outputSamples.append(mixed / Float(channelCount))
          nextOutputSourceFrame += resampleRatio
        }
      }

      processedSourceFrames = chunkEndFrame
      CMSampleBufferInvalidate(sampleBuffer)
    }

    if reader.status == .failed {
      throw IOSAudioDecodeError(
        code: "decodeFailed",
        message: reader.error?.localizedDescription ?? "Asset reader failed",
        details: nil
      )
    }

    guard !outputSamples.isEmpty else {
      return [
        "sampleRate": Int(autoAlignTargetSampleRate.rounded()),
        "pcmBytes": FlutterStandardTypedData(bytes: Data())
      ]
    }

    var pcmBytes = Data(capacity: outputSamples.count * MemoryLayout<UInt32>.size)
    for sample in outputSamples {
      var bits = sample.bitPattern.littleEndian
      withUnsafeBytes(of: &bits) { rawBuffer in
        pcmBytes.append(contentsOf: rawBuffer)
      }
    }

    return [
      "sampleRate": Int(autoAlignTargetSampleRate.rounded()),
      "pcmBytes": FlutterStandardTypedData(bytes: pcmBytes)
    ]
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var textEmbeddingHandler: IOSTextEmbeddingHandler?
  private var audioDecodeHandler: IOSAudioDecodeHandler?
  private var notificationPermissionHandler: NotificationPermissionHandler?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // PostHog 必须在 Flutter 插件注册前完成 setup，原因有二：
    // 1. SDK 需要在 didBecomeActive 通知到达前注册 NotificationCenter observer，
    //    否则首次 Application Opened 必丢（observer 不追溯历史通知）。
    // 2. posthog_flutter 插件自带的 plist 自动 init（initPlugin）不支持 sessionReplay 配置，
    //    且 PostHog iOS SDK 二次 setup 是 no-op，会让 Dart 端 sessionReplay=true 失效。
    // 因此 Info.plist 设置 com.posthog.posthog.AUTO_INIT=false 关闭插件自动 init，
    // 这里直接用完整配置（含 sessionReplay）启动 SDK。
    setupPostHogNative()

    // flutter_local_notifications 要求显式设置 delegate，
    // 否则通知点击回调不会转发到插件（iOS 端不会自动设置）。
    UNUserNotificationCenter.current().delegate = self

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Flutter 引擎就绪后回调（Scene 生命周期下 window 由 SceneDelegate 创建，
  /// 不能在 didFinishLaunching 里取 window.rootViewController）。
  /// 插件注册与原生 MethodChannel 都在这里建立。
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let networkChannel = FlutterMethodChannel(
      name: "top.echo-loop/network",
      binaryMessenger: messenger
    )
    networkChannel.setMethodCallHandler { (call, result) in
      if call.method == "triggerNetworkPermission" {
        guard let args = call.arguments as? [String: String],
              let urlString = args["url"],
              let url = URL(string: urlString) else {
          result(["ok": false, "reason": "invalid_url"])
          return
        }
        // method channel result 只允许回一次；两个异步回调可能竞争。
        // dataTask 回调与 5s 超时回调存在竞争，用 hasResponded 守护避免双发。
        var hasResponded = false
        let respond: ([String: Any]) -> Void = { payload in
          DispatchQueue.main.async {
            if hasResponded { return }
            hasResponded = true
            result(payload)
          }
        }
        URLSession.shared.dataTask(with: url) { _, _, error in
          respond(["ok": error == nil])
        }.resume()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
          respond(["ok": false, "reason": "timeout"])
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let subscriptionManagementChannel = FlutterMethodChannel(
      name: "top.echo-loop/subscription_management",
      binaryMessenger: messenger
    )
    subscriptionManagementChannel.setMethodCallHandler { [weak self] (call, result) in
      if call.method == "openManageSubscriptions" {
        self?.openManageSubscriptions(result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let deviceInfoChannel = FlutterMethodChannel(
      name: "top.echo-loop/device_info",
      binaryMessenger: messenger
    )
    deviceInfoChannel.setMethodCallHandler { (call, result) in
      if call.method == "getDeviceInfo" {
        result(self.deviceInfo())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    textEmbeddingHandler = IOSTextEmbeddingHandler(binaryMessenger: messenger)
    audioDecodeHandler = IOSAudioDecodeHandler(binaryMessenger: messenger)
    notificationPermissionHandler = NotificationPermissionHandler(binaryMessenger: messenger)
  }

  private func deviceInfo() -> [String: Any] {
    let device = UIDevice.current
    return [
      "deviceName": device.name,
      "deviceModel": device.model,
      "modelIdentifier": modelIdentifier(),
      "systemName": device.systemName,
      "systemVersion": device.systemVersion,
      "isPhysicalDevice": !isSimulator()
    ]
  }

  private func modelIdentifier() -> String {
    var systemInfo = utsname()
    uname(&systemInfo)
    let mirror = Mirror(reflecting: systemInfo.machine)
    let identifier = mirror.children.reduce(into: "") { result, element in
      guard let value = element.value as? Int8, value != 0 else { return }
      result.append(String(UnicodeScalar(UInt8(value))))
    }
    return identifier
  }

  private func isSimulator() -> Bool {
    #if targetEnvironment(simulator)
    return true
    #else
    return false
    #endif
  }

  /// 打开 iOS 系统订阅管理页。
  ///
  /// 使用 StoreKit 原生入口而不是浏览器 URL；Dart 侧会在本方法不可用或失败时回退
  /// App Store 订阅管理链接，兼容旧系统与异常场景。
  private func openManageSubscriptions(result: @escaping FlutterResult) {
    guard #available(iOS 15.0, *) else {
      result(FlutterError(
        code: "unsupported",
        message: "StoreKit subscription management requires iOS 15 or later",
        details: nil
      ))
      return
    }

    let foregroundScene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }

    guard let scene = foregroundScene else {
      result(FlutterError(
        code: "no_scene",
        message: "No foreground UIWindowScene for subscription management",
        details: nil
      ))
      return
    }

    Task { @MainActor in
      do {
        try await AppStore.showManageSubscriptions(in: scene)
        result(true)
      } catch {
        result(FlutterError(
          code: "open_failed",
          message: error.localizedDescription,
          details: nil
        ))
      }
    }
  }

  /// 从 Info.plist 读取 Project Token/Host，构造完整 PostHog 配置（含 Session Replay）并启动 SDK。
  ///
  /// 与 posthog_flutter 插件 initPlugin 的差异：插件版本不支持 sessionReplay 配置项，
  /// 这里手动启用 sessionReplay=true 才能让 iOS 录制生效。
  ///
  /// 配置项需与 lib/analytics/channels/posthog_channel.dart 保持一致：
  /// SDK 已 init 后 Dart 端二次 setup 是 no-op（PostHogSDK.swift:90-96），
  /// 所以 personProfiles / flushAt / flushIntervalSeconds 必须在这里就设上。
  private func setupPostHogNative() {
    let bundle = Bundle.main
    guard
      let projectToken = bundle.object(forInfoDictionaryKey: "com.posthog.posthog.PROJECT_TOKEN") as? String,
      !projectToken.isEmpty
    else {
      return
    }
    let host = (bundle.object(forInfoDictionaryKey: "com.posthog.posthog.POSTHOG_HOST") as? String)
      ?? PostHogConfig.defaultHost
    let captureLifecycle = (bundle.object(
      forInfoDictionaryKey: "com.posthog.posthog.CAPTURE_APPLICATION_LIFECYCLE_EVENTS"
    ) as? Bool) ?? true

    // 必须在 PostHogSDK.shared.setup 之前设置：
    // PostHogReplayIntegration.install() 内部立即调 start()，start() 用 isNotFlutter()
    // （检查 postHogSdkName != "posthog-flutter"）决定是否启动原生 viewLayoutPublisher
    // 截图通路。该判断只在 start() 中执行一次，订阅后无法撤销。如果此处不预设 sdkName，
    // 默认值是 "posthog-ios"，会导致原生 + Dart PostHogWidget 同时发 $snapshot，重复采集。
    postHogSdkName = "posthog-flutter"

    let config = PostHogConfig(projectToken: projectToken, host: host)
    config.captureScreenViews = false
    config.captureApplicationLifecycleEvents = captureLifecycle
    config.personProfiles = .always
    config.flushAt = 5
    config.flushIntervalSeconds = 3
    config.sessionReplay = true
    // Flutter 端走 dart:io HttpClient 而非 iOS URLSession，关闭网络遥测避免误报。
    config.sessionReplayConfig.captureNetworkTelemetry = false

    PostHogSDK.shared.setup(config)
  }
}
