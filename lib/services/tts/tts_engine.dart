/// Edge 句子音频合成所需的配置与引擎契约。
library;

/// Edge 句子合成参数。
class TtsSpeechConfig {
  final String languageTag;
  final String? voiceName;

  const TtsSpeechConfig({required this.languageTag, this.voiceName});
}

/// 合成结果（产出的本地音频文件信息）。
class TtsSynthesisResult {
  final String filePath;
  final String format;
  final int? sampleRate;

  const TtsSynthesisResult({
    required this.filePath,
    required this.format,
    this.sampleRate,
  });
}

/// Edge 句子音频合成接口。
abstract interface class TtsEngine {
  Future<void> initialize();

  Future<void> applyConfig(TtsSpeechConfig config);

  Future<TtsSynthesisResult?> synthesize(
    String text, {
    required String outputDir,
    required String baseName,
    TtsSpeechConfig? config,
  });

  Future<bool> speakLive(String text);

  Future<void> stop();

  Future<void> dispose();
}
