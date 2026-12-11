/// 使用共享积分的 AI 功能，用于标识请求来源和额度提示。
library;

/// AI 功能标识。
enum PremiumFeature {
  /// AI 句子翻译（后端 LLM）。
  aiTranslation,

  /// AI 句子解析（后端 LLM）。
  aiAnalysis,

  /// AI 意群切分（后端 LLM）。
  aiSenseGroup,

  /// AI 单词深度解析（后端 LLM）。
  aiWordAnalysis,

  /// AI 转录字幕（后端转录算力，最耗成本）。
  aiTranscription,

  /// AI 对话助手（后端 LLM 多轮对话）。
  aiChat,

  /// AI 复述评估（后端转录和语言模型评估）。
  aiRetellReview,

  /// 跟读云端识别。
  aiListenRepeat,
}
