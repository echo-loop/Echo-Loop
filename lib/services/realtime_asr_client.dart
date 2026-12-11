/// 付费跟读 / 复述使用的实时 ASR 会话与 provider WebSocket。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show CompressionOptions, WebSocket;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/io.dart';

import '../models/realtime_asr_session.dart';
import '../features/subscription/models/ai_quota_rejection.dart';
import 'app_logger.dart';
import 'app_notice.dart';
import 'backend_dio.dart';
import 'realtime_asr_transcript_accumulator.dart';
import 'runtime_endpoint_router.dart';
import '../config/api_config.dart';
import '../providers/package_info_provider.dart';
import '../features/auth/providers/auth_providers.dart';

enum RealtimeAsrFeature { retellReview, listenRepeat }

class RealtimeAsrException implements Exception {
  const RealtimeAsrException(this.code, this.message, {this.quotaRejection});
  final String code;
  final String message;
  final AiQuotaRejection? quotaRejection;
  @override
  String toString() => 'RealtimeAsrException($code, $message)';
}

/// 已连接的 provider 流。调用方负责发送 PCM，并在录音结束时 finalize。
abstract interface class RealtimeAsrConnection {
  Future<void> get ready;
  Stream<String> get transcripts;
  Future<String> get finalTranscript;
  void addAudio(Uint8List pcmS16le);
  Future<String> finish({Duration timeout = const Duration(seconds: 10)});
  Future<void> cancel();
}

/// 录音启动与实时会话并行时，按序暂存连接就绪前的 PCM 帧。
class RealtimeAsrCaptureSession {
  RealtimeAsrCaptureSession({
    required Future<RealtimeAsrConnection> connectionFuture,
    required this._onFailure,
    this.maxStartupDuration = const Duration(seconds: 10),
    this.maxBufferedBytes = 10 * 1024 * 1024,
  }) : assert(maxBufferedBytes > 0) {
    _connectionFuture = connectionFuture
        .then((connection) async {
          if (_closed || _failed) {
            await connection.cancel();
            throw const RealtimeAsrException('cancelled', '实时识别已取消');
          }
          _connection = connection;
          await connection.ready;
          if (_closed || _failed) {
            await connection.cancel();
            throw const RealtimeAsrException('cancelled', '实时识别已取消');
          }
          _ready = true;
          _startupTimer.cancel();
          AppLogger.log('RealtimeAsr', 'Provider 已就绪，待发送字节=$_bufferedBytes');
          _audioFrames.stream.listen(
            (frame) {
              _bufferedBytes -= frame.length;
              connection.addAudio(frame);
            },
            onError: (Object error, StackTrace stack) => _fail(error),
            onDone: () {},
          );
          return connection;
        })
        .catchError((Object error) {
          _fail(error);
          throw error;
        });
    _startupTimer = Timer(maxStartupDuration, () {
      if (!_ready && !_closed) {
        _fail(const RealtimeAsrException('startup_timeout', '实时识别连接超时'));
      }
    });
    unawaited(_connectionFuture.then<void>((_) {}, onError: (Object _) {}));
  }

  final Duration maxStartupDuration;
  final int maxBufferedBytes;
  final void Function(RealtimeAsrException error) _onFailure;
  final StreamController<Uint8List> _audioFrames =
      StreamController<Uint8List>();
  late final Future<RealtimeAsrConnection> _connectionFuture;
  late final Timer _startupTimer;
  RealtimeAsrConnection? _connection;
  int _bufferedBytes = 0;
  bool _ready = false;
  bool _closed = false;
  bool _failed = false;

  bool get isReady => _ready && !_failed;
  Future<void> get ready => _connectionFuture.then<void>((_) {});
  Stream<String> get transcripts =>
      _connection?.transcripts ?? const Stream.empty();

  void addAudio(Uint8List frame) {
    if (_closed || _failed || frame.isEmpty) return;
    if (!_ready && _bufferedBytes + frame.length > maxBufferedBytes) {
      _fail(const RealtimeAsrException('buffer_limit', '实时识别音频缓存已满'));
      return;
    }
    _bufferedBytes += frame.length;
    _audioFrames.add(frame);
  }

  Future<String> finish({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_closed || _failed) {
      throw const RealtimeAsrException('not_ready', '实时识别会话未就绪');
    }
    if (!_ready) {
      _fail(
        const RealtimeAsrException(
          'recording_ended_before_ready',
          '录音结束时实时识别仍未就绪',
        ),
      );
      throw const RealtimeAsrException(
        'recording_ended_before_ready',
        '录音结束时实时识别仍未就绪',
      );
    }
    await _audioFrames.close();
    final connection = await _connectionFuture;
    try {
      return await connection.finish(timeout: timeout);
    } catch (error) {
      _fail(error);
      rethrow;
    }
  }

  Future<void> cancel() async {
    if (_closed) return;
    _closed = true;
    _startupTimer.cancel();
    unawaited(_audioFrames.close());
    final connection = _connection;
    if (connection != null) await connection.cancel();
  }

  void _fail(Object error) {
    if (_failed || _closed) return;
    _failed = true;
    _startupTimer.cancel();
    final exception = error is RealtimeAsrException
        ? error
        : RealtimeAsrException(
            'connection_failed',
            error.runtimeType.toString(),
          );
    AppLogger.log(
      'RealtimeAsr',
      '实时会话失败 code=${exception.code} bufferedBytes=$_bufferedBytes',
    );
    if (exception.quotaRejection == null) {
      appNoticeBus.publish(
        AppNotice(
          message: AppNoticeMessage.realtimeAsrUnavailable,
          dedupeKey: 'realtime-asr-${DateTime.now().microsecondsSinceEpoch}',
          presentation: AppNoticePresentation.snackbar,
        ),
      );
    }
    _onFailure(exception);
    unawaited(_audioFrames.close());
    unawaited(_connection?.cancel() ?? Future<void>.value());
  }
}

abstract interface class RealtimeAsrTransport {
  Future<RealtimeAsrConnection> connect(RealtimeAsrSession session);
}

class RealtimeAsrSessionService {
  RealtimeAsrSessionService(this._dio);
  final Dio _dio;

  Future<RealtimeAsrSession> createSession({
    required RealtimeAsrFeature feature,
    required String accessToken,
    String language = 'en',
  }) async {
    final path = switch (feature) {
      RealtimeAsrFeature.retellReview =>
        '/api/v1/evaluate-review/realtime-session',
      RealtimeAsrFeature.listenRepeat =>
        '/api/v1/evaluate-listen-repeat/realtime-session',
    };
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        path,
        data: {'language': language},
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
      final body = response.data;
      if (body == null) {
        throw const RealtimeAsrException('invalid_response', '会话配置为空');
      }
      final session = RealtimeAsrSession.fromJson(body);
      AppLogger.log(
        'RealtimeAsr',
        '签发会话 feature=${feature.name} provider=${session.provider.name} '
            'model=${session.model} limit=${session.maxSessionDurationSeconds}s',
      );
      return session;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final rejection = AiQuotaRejection.fromResponseData(error.response?.data);
      final responseCode = error.response?.data is Map
          ? (error.response?.data as Map)['code']
          : null;
      final quotaCode = switch (responseCode) {
        'quota_exceeded' ||
        'paid_required' ||
        'feature_disabled' => responseCode as String,
        _ => 'paid_required',
      };
      final isQuota = AiQuotaRejection.isQuotaResponse(
        status,
        error.response?.data,
      );
      final code = switch (status) {
        401 => 'auth_required',
        _ when isQuota => quotaCode,
        503 => 'unavailable',
        _ => 'request_failed',
      };
      AppLogger.log(
        'RealtimeAsr',
        '会话创建失败 feature=${feature.name} status=${status ?? 'network'}',
      );
      throw RealtimeAsrException(
        code,
        error.message ?? '实时识别会话创建失败',
        quotaRejection: isQuota ? rejection : null,
      );
    } on FormatException catch (error) {
      AppLogger.log('RealtimeAsr', '会话响应格式错误: ${error.message}');
      throw RealtimeAsrException('invalid_response', error.message);
    }
  }
}

/// 实时识别仓库：组合后端会话凭证与 provider transport。
class RealtimeAsrRepository {
  const RealtimeAsrRepository(this._sessionService, this._transport);

  final RealtimeAsrSessionService _sessionService;
  final RealtimeAsrTransport _transport;

  Future<RealtimeAsrConnection> openSession({
    required RealtimeAsrFeature feature,
    required String accessToken,
    String language = 'en',
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final session = await _sessionService.createSession(
          feature: feature,
          accessToken: accessToken,
          language: language,
        );
        return await _transport.connect(session);
      } on RealtimeAsrException catch (error) {
        final canRetry =
            attempt == 0 &&
            const {
              'unavailable',
              'provider_unavailable',
              'request_failed',
            }.contains(error.code);
        if (!canRetry) rethrow;
        AppLogger.log(
          'RealtimeAsr',
          '实时会话启动瞬时失败，重试一次 feature=${feature.name} code=${error.code}',
        );
      }
    }
    throw const RealtimeAsrException('provider_unavailable', '实时识别连接失败');
  }
}

class IoRealtimeAsrTransport implements RealtimeAsrTransport {
  const IoRealtimeAsrTransport();

  @override
  Future<RealtimeAsrConnection> connect(RealtimeAsrSession session) async {
    final adapter = _RealtimeAsrProviderAdapter.forProvider(session.provider);
    final request = adapter.connectionRequest(session);
    try {
      final socket = IOWebSocketChannel(
        WebSocket.connect(
          request.uri.toString(),
          headers: request.headers,
          compression: CompressionOptions.compressionOff,
        ).timeout(const Duration(seconds: 12)),
      );
      await socket.ready;
      return _ProviderRealtimeAsrConnection(socket, session, adapter);
    } on Object catch (error) {
      AppLogger.log(
        'RealtimeAsr',
        'provider WebSocket 连接失败 provider=${session.provider.name} '
            'type=${error.runtimeType}',
      );
      throw const RealtimeAsrException('provider_unavailable', '实时识别连接失败');
    }
  }
}

class _RealtimeAsrConnectionRequest {
  const _RealtimeAsrConnectionRequest(this.uri, this.headers);

  final Uri uri;
  final Map<String, String> headers;
}

/// Provider 协议适配器必须一次性实现建连参数和整个流式协议生命周期。
/// 新 Provider 只能通过穷尽工厂注册，不能只接入其中一个协议阶段。
abstract interface class _RealtimeAsrProviderAdapter {
  static _RealtimeAsrProviderAdapter forProvider(
    RealtimeAsrProvider provider,
  ) => switch (provider) {
    RealtimeAsrProvider.bailian => _BailianRealtimeAsrAdapter(),
    RealtimeAsrProvider.soniox => _SonioxRealtimeAsrAdapter(),
    RealtimeAsrProvider.elevenlabs => _ElevenLabsRealtimeAsrAdapter(),
  };

  _RealtimeAsrConnectionRequest connectionRequest(RealtimeAsrSession session);
  void start(_ProviderRealtimeAsrConnection connection);
  void addAudio(_ProviderRealtimeAsrConnection connection, Uint8List pcmS16le);
  void finish(_ProviderRealtimeAsrConnection connection);
  void handleMessage(
    _ProviderRealtimeAsrConnection connection,
    Map<String, dynamic> message,
  );
}

class _SonioxRealtimeAsrAdapter implements _RealtimeAsrProviderAdapter {
  @override
  _RealtimeAsrConnectionRequest connectionRequest(RealtimeAsrSession session) =>
      _providerConnectionRequest(session);

  @override
  void start(_ProviderRealtimeAsrConnection connection) {
    connection.sendJson({
      'api_key': connection.session.token,
      ...connection.session.options,
    });
    connection.markReady();
  }

  @override
  void addAudio(_ProviderRealtimeAsrConnection connection, Uint8List audio) =>
      connection.sendAudio(audio);

  @override
  void finish(_ProviderRealtimeAsrConnection connection) =>
      connection.sendJson({'type': 'finalize'});

  @override
  void handleMessage(
    _ProviderRealtimeAsrConnection connection,
    Map<String, dynamic> message,
  ) {
    final tokens = message['tokens'];
    if (tokens is List) {
      String tokenText(bool isFinal) => tokens
          .whereType<Map>()
          .where((token) => (token['is_final'] == true) == isFinal)
          .map((token) => token['text'])
          .whereType<String>()
          .where((text) => text != '<fin>' && text != '<end>')
          .join();
      connection.updateTranscript(
        committedText: tokenText(true),
        partialText: tokenText(false),
      );
      if (tokens.any((token) => token is Map && token['text'] == '<fin>')) {
        connection.completeFinal();
      }
    }
    if (message['finished'] == true || message['type'] == 'session_finished') {
      connection.completeFinal();
    }
  }
}

class _BailianRealtimeAsrAdapter implements _RealtimeAsrProviderAdapter {
  final String _taskId = _newTaskId();
  final List<Uint8List> _pendingAudio = [];
  bool _taskStarted = false;

  @override
  _RealtimeAsrConnectionRequest connectionRequest(RealtimeAsrSession session) =>
      _providerConnectionRequest(session, includeOptionsInQuery: true);

  @override
  void start(_ProviderRealtimeAsrConnection connection) {
    connection.sendJson({
      'header': {
        'action': 'run-task',
        'task_id': _taskId,
        'streaming': 'duplex',
      },
      'payload': {
        'task_group': 'audio',
        'task': 'asr',
        'function': 'recognition',
        'model': connection.session.model,
        'parameters': {'format': 'pcm', 'sample_rate': 16000},
        'input': {},
      },
    });
  }

  @override
  void addAudio(_ProviderRealtimeAsrConnection connection, Uint8List audio) {
    if (_taskStarted) {
      connection.sendAudio(audio);
    } else {
      _pendingAudio.add(audio);
    }
  }

  @override
  void finish(_ProviderRealtimeAsrConnection connection) {
    connection.sendJson({
      'header': {'action': 'finish-task', 'task_id': _taskId},
      'payload': {'input': {}},
    });
  }

  @override
  void handleMessage(
    _ProviderRealtimeAsrConnection connection,
    Map<String, dynamic> message,
  ) {
    final header = message['header'];
    if (header is Map && header['event'] == 'task-started') {
      _taskStarted = true;
      connection.markReady();
      for (final chunk in _pendingAudio) {
        connection.sendAudio(chunk);
      }
      _pendingAudio.clear();
    }
    final payload = message['payload'];
    if (payload is Map) {
      final output = payload['output'];
      if (output is Map) {
        final sentence = output['sentence'];
        if (sentence is Map) {
          final id = sentence['sentence_id'];
          final text = sentence['text'];
          if (sentence['heartbeat'] != true && id is int && text is String) {
            connection.updateSegment(id: id, text: text);
          }
        } else {
          final text = output['text'] ?? sentence;
          if (text is String && text.trim().isNotEmpty) {
            connection.mergeSnapshot(text);
          }
        }
      }
    }
    if (header is Map && header['event'] == 'task-finished') {
      connection.completeFinal();
    }
  }
}

class _ElevenLabsRealtimeAsrAdapter implements _RealtimeAsrProviderAdapter {
  @override
  _RealtimeAsrConnectionRequest connectionRequest(RealtimeAsrSession session) =>
      _providerConnectionRequest(session);

  @override
  void start(_ProviderRealtimeAsrConnection connection) {
    // session_started 服务端事件表示连接已就绪。
  }

  @override
  void addAudio(_ProviderRealtimeAsrConnection connection, Uint8List audio) {
    connection.sendJson({
      'message_type': 'input_audio_chunk',
      'audio_base_64': base64Encode(audio),
      'sample_rate': 16000,
    });
  }

  @override
  void finish(_ProviderRealtimeAsrConnection connection) {
    connection.sendJson({
      'message_type': 'input_audio_chunk',
      'audio_base_64': '',
      'sample_rate': 16000,
      'commit': true,
    });
  }

  @override
  void handleMessage(
    _ProviderRealtimeAsrConnection connection,
    Map<String, dynamic> message,
  ) {
    if (message['message_type'] == 'session_started') connection.markReady();
    final text = message['text'];
    if (text is String) {
      if (message['message_type'] == 'committed_transcript') {
        connection.updateTranscript(committedText: text);
      } else {
        connection.updateTranscript(partialText: text);
      }
      if (connection.isFinishing &&
          message['message_type'] == 'committed_transcript') {
        connection.completeFinal();
      }
    }
  }
}

_RealtimeAsrConnectionRequest _providerConnectionRequest(
  RealtimeAsrSession session, {
  bool includeOptionsInQuery = false,
}) {
  final query = <String, String>{...session.url.queryParameters};
  if (session.authType == 'query_token') query['token'] = session.token;
  if (includeOptionsInQuery || session.authType == 'query_token') {
    query.addAll(session.options.map((key, value) => MapEntry(key, '$value')));
  }
  return _RealtimeAsrConnectionRequest(
    session.url.replace(queryParameters: query),
    session.authType == 'authorization_bearer'
        ? {'Authorization': 'Bearer ${session.token}'}
        : const {},
  );
}

class _ProviderRealtimeAsrConnection implements RealtimeAsrConnection {
  _ProviderRealtimeAsrConnection(this._socket, this.session, this._adapter) {
    _sessionLimitTimer = Timer(
      Duration(seconds: session.maxSessionDurationSeconds),
      () {
        _fail(const RealtimeAsrException('session_limit', '实时识别已达到时长上限'));
        unawaited(_socket.sink.close());
      },
    );
    _subscription = _socket.stream.listen(
      _handleMessage,
      onError: _fail,
      onDone: _handleDone,
      cancelOnError: true,
    );
    unawaited(_final.future.then<void>((_) {}, onError: (Object _) {}));
    _adapter.start(this);
  }

  final IOWebSocketChannel _socket;
  final RealtimeAsrSession session;
  final _RealtimeAsrProviderAdapter _adapter;
  final _transcripts = StreamController<String>.broadcast();
  final _readyCompleter = Completer<void>();
  final _final = Completer<String>();
  late final StreamSubscription<Object?> _subscription;
  final _transcriptAccumulator = RealtimeAsrTranscriptAccumulator();
  String _latestTranscript = '';
  bool _finished = false;
  bool _cancelled = false;
  late final Timer _sessionLimitTimer;

  bool get isFinishing => _finished;

  @override
  Stream<String> get transcripts => _transcripts.stream;
  @override
  Future<void> get ready => _readyCompleter.future;
  @override
  Future<String> get finalTranscript => _final.future;

  @override
  void addAudio(Uint8List pcmS16le) {
    if (_finished || pcmS16le.isEmpty) return;
    _adapter.addAudio(this, pcmS16le);
  }

  @override
  Future<String> finish({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_finished) return finalTranscript;
    _finished = true;
    _adapter.finish(this);
    try {
      final transcript = await finalTranscript.timeout(timeout);
      await cancel();
      if (transcript.trim().isEmpty) {
        AppLogger.log(
          'RealtimeAsr',
          '实时会话正常结束但没有转录文本 provider=${session.provider.name}',
        );
      }
      return transcript.trim();
    } on TimeoutException {
      final partialTranscript = _latestTranscript.trim();
      await cancel();
      if (partialTranscript.isNotEmpty) {
        AppLogger.log(
          'RealtimeAsr',
          'finalize 等待超时，使用已收到的部分转录 '
              'provider=${session.provider.name} transcriptLen=${partialTranscript.length}',
        );
        return partialTranscript;
      }
      throw const RealtimeAsrException('timeout', '实时识别等待超时');
    }
  }

  @override
  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    _sessionLimitTimer.cancel();
    await _socket.sink.close();
    await _subscription.cancel();
    await _transcripts.close();
    if (!_final.isCompleted) {
      _final.completeError(const RealtimeAsrException('cancelled', '实时识别已取消'));
    }
  }

  void sendJson(Map<String, Object?> message) =>
      _socket.sink.add(jsonEncode(message));

  void sendAudio(Uint8List audio) => _socket.sink.add(audio);

  void markReady() {
    AppLogger.log(
      'RealtimeAsr',
      'provider 任务就绪 provider=${session.provider.name}',
    );
    _completeReady();
  }

  void updateTranscript({String committedText = '', String partialText = ''}) {
    _transcriptAccumulator.update(
      committedText: committedText,
      partialText: partialText,
    );
    _emitTranscript(_transcriptAccumulator.transcript);
  }

  void updateSegment({required int id, required String text}) {
    _transcriptAccumulator.updateSegment(id: id, text: text);
    _emitTranscript(_transcriptAccumulator.transcript);
  }

  void mergeSnapshot(String text) {
    _transcriptAccumulator.mergeSnapshot(text);
    _emitTranscript(_transcriptAccumulator.transcript);
  }

  void _handleMessage(Object? message) {
    if (message is! String) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(message);
    } on FormatException {
      _fail(const RealtimeAsrException('invalid_message', '识别服务返回无效消息'));
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    if (_handleProviderError(decoded)) return;
    _adapter.handleMessage(this, decoded);
  }

  bool _handleProviderError(Map<String, dynamic> decoded) {
    final header = decoded['header'];
    final event = header is Map ? header['event'] : decoded['type'];
    final errorCode = header is Map
        ? header['error_code']
        : decoded['error_code'];
    final errorMessage = header is Map
        ? header['error_message']
        : decoded['error'] ?? decoded['message'];
    if (errorCode != null || event == 'task-failed') {
      AppLogger.log(
        'RealtimeAsr',
        'provider 任务失败 provider=${session.provider.name} '
            'errorCode=${errorCode ?? 'unknown'} '
            'message=${errorMessage ?? 'unknown'}',
      );
      _fail(
        RealtimeAsrException(
          'provider_error',
          '${errorCode ?? 'task-failed'}: ${errorMessage ?? 'unknown'}',
        ),
      );
      return true;
    }
    return false;
  }

  void _emitTranscript(String transcript) {
    if (transcript.trim().isEmpty) return;
    _latestTranscript = transcript;
    _transcripts.add(transcript);
  }

  void completeFinal() {
    _sessionLimitTimer.cancel();
    if (_final.isCompleted) return;
    _final.complete(_latestTranscript);
  }

  void _completeReady() {
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
  }

  void _handleDone() {
    _sessionLimitTimer.cancel();
    AppLogger.log(
      'RealtimeAsr',
      'provider 连接关闭 provider=${session.provider.name} '
          'closeCode=${_socket.closeCode} closeReason=${_socket.closeReason} '
          'finished=$_finished',
    );
    if (!_finished && !_cancelled) {
      _fail(
        RealtimeAsrException(
          'connection_lost',
          '实时识别连接中断 closeCode=${_socket.closeCode} '
              'closeReason=${_socket.closeReason}',
        ),
      );
      return;
    }
    if (!_final.isCompleted) _final.complete(_latestTranscript);
  }

  void _fail(Object error, [StackTrace? stackTrace]) {
    _sessionLimitTimer.cancel();
    unawaited(_socket.sink.close());
    AppLogger.log(
      'RealtimeAsr',
      'provider 流错误 provider=${session.provider.name} type=${error.runtimeType}',
    );
    if (!_final.isCompleted) _final.completeError(error, stackTrace);
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.completeError(error, stackTrace);
    }
    if (!_transcripts.isClosed) _transcripts.addError(error, stackTrace);
  }
}

String _newTaskId() => const Uuid().v4();

final realtimeAsrTransportProvider = Provider<RealtimeAsrTransport>(
  (ref) => const IoRealtimeAsrTransport(),
);

final realtimeAsrRepositoryProvider = Provider<RealtimeAsrRepository>((ref) {
  final dio = createAuthenticatedBackendDio(
    tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
    baseUrl: apiBaseUrl,
    endpointRouter: runtimeEndpointRouter,
    appVersion: readAppVersion(ref),
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 15),
    apiLogTag: 'REALTIME-ASR-API',
  );
  ref.onDispose(() => dio.close());
  return RealtimeAsrRepository(
    RealtimeAsrSessionService(dio),
    ref.watch(realtimeAsrTransportProvider),
  );
});
