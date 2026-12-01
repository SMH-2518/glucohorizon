import 'dart:typed_data';

/// Abstract contract for edge neural inference engines.
///
/// Designed with clean decoupling so the inference layer can be swapped
/// (e.g. to custom C++ AVX2 Dart FFI) without modifying DSP or UI code.
abstract class InferenceEngine {
  /// Compiles runtime graph and prepares model weights in memory.
  Future<void> init();

  /// Runs forward pass with temporal [1, 6, 3] and static [1, 5] tensors.
  ///
  /// Returns a 3-element probability array: `[probNormal, probHypo, probHyper]`.
  Future<List<double>> predict(Float32List temporal, Float32List staticFeatures);

  /// Releases native memory, sessions, and underlying hardware resources.
  Future<void> dispose();
}
