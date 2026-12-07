import 'dart:typed_data';

/// VAD 推理模型的生命周期与逐帧预测合同。
abstract interface class VadModel {
  Future<void> init();
  Future<double> predict(Float32List frame);
  void reset();
  Future<void> dispose();
}
