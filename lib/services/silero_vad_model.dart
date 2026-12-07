import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'vad_model.dart';

/// 封装项目内 Silero VAD v6.3 流式模型的 ONNX 推理。
class SileroVadModel implements VadModel {
  SileroVadModel({OnnxRuntime? runtime, OrtSessionOptions? sessionOptions})
    : _runtime = runtime ?? OnnxRuntime(),
      _sessionOptions =
          sessionOptions ??
          OrtSessionOptions(intraOpNumThreads: 2, interOpNumThreads: 1);

  static const String assetPath = 'assets/models/silero_vad_v6.onnx';
  static const int sampleRate = 16000;
  static const int frameSamples = 512;
  static const int contextSamples = 64;
  static const int stateElements = 2 * 128;

  final OnnxRuntime _runtime;
  final OrtSessionOptions _sessionOptions;
  OrtSession? _session;
  OrtValue? _stateTensor;
  OrtValue? _sampleRateTensor;
  Float32List _context = Float32List(contextSamples);
  Future<void> _predictionTail = Future<void>.value();
  bool _disposed = false;
  bool _needsStateReset = false;

  @override
  Future<void> init() async {
    if (_disposed) throw StateError('Silero VAD model has been disposed');
    if (_session != null) return;
    final session = await _runtime.createSessionFromAsset(
      assetPath,
      options: _sessionOptions,
    );
    const requiredInputs = {'input', 'state', 'sr'};
    const requiredOutputs = {'output', 'stateN'};
    if (!session.inputNames.toSet().containsAll(requiredInputs) ||
        !session.outputNames.toSet().containsAll(requiredOutputs)) {
      await session.close();
      throw StateError(
        'Unexpected Silero VAD model signature: '
        'inputs=${session.inputNames} outputs=${session.outputNames}',
      );
    }
    try {
      _stateTensor = await OrtValue.fromList(Float32List(stateElements), [
        2,
        1,
        128,
      ]);
      _sampleRateTensor = await OrtValue.fromList(
        Int64List.fromList([sampleRate]),
        [1],
      );
      _session = session;
    } catch (_) {
      await _stateTensor?.dispose();
      _stateTensor = null;
      await _sampleRateTensor?.dispose();
      _sampleRateTensor = null;
      await session.close();
      rethrow;
    }
  }

  /// 返回当前 512-sample 帧的人声概率；调用会按音频顺序串行执行。
  @override
  Future<double> predict(Float32List frame) {
    if (frame.length != frameSamples) {
      return Future<double>.error(
        ArgumentError.value(
          frame.length,
          'frame.length',
          'Expected 512 samples',
        ),
      );
    }
    final result = Completer<double>();
    _predictionTail = _predictionTail.then((_) async {
      try {
        result.complete(await _predict(frame));
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }

  Future<double> _predict(Float32List frame) async {
    if (_disposed) throw StateError('Silero VAD model has been disposed');
    final session = _session;
    if (session == null) {
      throw StateError('Silero VAD model is not initialized');
    }
    final sampleRateTensor = _sampleRateTensor;
    if (sampleRateTensor == null) {
      throw StateError('Silero VAD sample rate tensor is not initialized');
    }
    if (_needsStateReset) {
      final previousState = _stateTensor;
      _stateTensor = await OrtValue.fromList(Float32List(stateElements), [
        2,
        1,
        128,
      ]);
      _needsStateReset = false;
      await previousState?.dispose();
    }
    final stateTensor = _stateTensor;
    if (stateTensor == null) {
      throw StateError('Silero VAD state tensor is not initialized');
    }

    final inputSamples = Float32List(contextSamples + frameSamples)
      ..setRange(0, contextSamples, _context)
      ..setRange(contextSamples, contextSamples + frameSamples, frame);
    final input = await OrtValue.fromList(inputSamples, [1, 576]);
    Map<String, OrtValue>? outputs;
    var retainedState = false;
    try {
      outputs = await session.run({
        'input': input,
        'state': stateTensor,
        'sr': sampleRateTensor,
      });
      final output = outputs['output'];
      final nextState = outputs['stateN'];
      if (output == null || nextState == null) {
        throw StateError('Silero VAD model omitted output or stateN');
      }
      final probabilities = await output.asFlattenedList();
      final stateShape = nextState.shape;
      if (probabilities.length != 1 ||
          stateShape.length != 3 ||
          stateShape[0] != 2 ||
          stateShape[1] != 1 ||
          stateShape[2] != 128) {
        throw StateError(
          'Unexpected Silero VAD output shapes: '
          'output=${probabilities.length}, stateN=${nextState.shape}',
        );
      }
      final probability = (probabilities.single as num).toDouble();
      if (!probability.isFinite || probability < 0 || probability > 1) {
        throw StateError(
          'Silero VAD returned invalid probability: $probability',
        );
      }

      outputs.remove('stateN');
      _stateTensor = nextState;
      retainedState = true;
      _context = Float32List.fromList(
        frame.sublist(frameSamples - contextSamples),
      );
      return probability;
    } finally {
      await input.dispose();
      if (retainedState) await stateTensor.dispose();
      for (final value in outputs?.values ?? const <OrtValue>[]) {
        await value.dispose();
      }
    }
  }

  @override
  void reset() {
    _needsStateReset = true;
    _context = Float32List(contextSamples);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _predictionTail;
    final session = _session;
    _session = null;
    await _stateTensor?.dispose();
    _stateTensor = null;
    await _sampleRateTensor?.dispose();
    _sampleRateTensor = null;
    await session?.close();
  }
}
