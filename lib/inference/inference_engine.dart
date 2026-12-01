import 'dart:typed_data';

/// Abstract neural inference engine contract enabling runtime swap between
/// `flutter_onnxruntime` and future ARM64 NEON C++ Dart FFI kernels.
abstract class InferenceEngine {
  Future<void> init();

  /// Executes forward pass over temporal `[1, 6, 3]` and static `[1, 5]` inputs,
  /// returning `[P(Normal), P(Hypo), P(Hyper)]`.
  Future<List<double>> predict(Float32List temporal, Float32List staticFeatures);

  Future<void> dispose();
}
