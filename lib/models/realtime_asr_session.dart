/// 后端签发的实时 ASR 会话配置。
///
/// 凭证仅保存在内存中，不应写入日志或本地存储。
enum RealtimeAsrProvider { bailian, soniox, elevenlabs }

class RealtimeAsrSession {
  const RealtimeAsrSession({
    required this.provider,
    required this.model,
    required this.url,
    required this.token,
    required this.authType,
    required this.maxSessionDurationSeconds,
    required this.options,
  });

  final RealtimeAsrProvider provider;
  final String model;
  final Uri url;
  final String token;
  final String authType;
  final int maxSessionDurationSeconds;
  final Map<String, Object?> options;

  factory RealtimeAsrSession.fromJson(Map<String, dynamic> json) {
    final rawProvider = json['provider'];
    final model = json['model'];
    final rawUrl = json['url'];
    final token = json['token'];
    final auth = json['auth'];
    final maxDuration = json['maxSessionDurationSeconds'];
    final options = json['options'];
    final audio = json['audio'];
    if (rawProvider is! String ||
        model is! String ||
        rawUrl is! String ||
        token is! String ||
        auth is! Map ||
        auth['type'] is! String ||
        maxDuration is! int ||
        maxDuration < 1 ||
        options is! Map ||
        audio is! Map ||
        audio['format'] != 'pcm_s16le' ||
        audio['sampleRate'] != 16000 ||
        audio['channels'] != 1) {
      throw const FormatException('Invalid realtime ASR session response');
    }
    final provider = switch (rawProvider) {
      'bailian' => RealtimeAsrProvider.bailian,
      'soniox' => RealtimeAsrProvider.soniox,
      'elevenlabs' => RealtimeAsrProvider.elevenlabs,
      _ => throw const FormatException('Unsupported realtime ASR provider'),
    };
    final authType = auth['type'] as String;
    if ((authType != 'authorization_bearer' && authType != 'query_token') ||
        token.isEmpty) {
      throw const FormatException('Invalid realtime ASR credentials');
    }
    final url = Uri.tryParse(rawUrl);
    if (url == null || (url.scheme != 'wss' && url.scheme != 'ws')) {
      throw const FormatException('Invalid realtime ASR WebSocket URL');
    }
    return RealtimeAsrSession(
      provider: provider,
      model: model,
      url: url,
      token: token,
      authType: authType,
      maxSessionDurationSeconds: maxDuration,
      options: Map<String, Object?>.from(options),
    );
  }
}
