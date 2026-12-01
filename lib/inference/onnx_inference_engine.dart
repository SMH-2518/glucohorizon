import 'dart:typed_data';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'inference_engine.dart';

/// Production Edge Neural Inference Engine executing on-device forward passes
/// of `assets/cgm_model.onnx` via the `flutter_onnxruntime` package.
class OnnxInferenceEngine implements InferenceEngine {
  static const String modelAssetPath = 'assets/cgm_model.onnx';

  OrtSession? _session;
  String? _temporalInputName;
  String? _staticInputName;

  bool get isReady => _session != null;

  @override
  Future<void> init() async {
    if (_session != null) return;

    final onnxRuntime = OnnxRuntime();
    _session = await onnxRuntime.createSessionFromAsset(modelAssetPath);

    // Dynamically bind input tensor names from graph inspection
    final names = _session!.inputNames;
    for (final name in names) {
      final lower = name.toLowerCase();
      if (lower.contains('temporal')) {
        _temporalInputName = name;
      } else if (lower.contains('static')) {
        _staticInputName = name;
      }
    }

    _temporalInputName ??= names.isNotEmpty ? names[0] : 'temporal_input';
    _staticInputName ??= names.length > 1 ? names[1] : 'static_input';
  }

  @override
  Future<List<double>> predict(
    Float32List temporal,
    Float32List staticFeatures,
  ) async {
    if (_session == null) {
      await init();
    }

    OrtValue? temporalValue;
    OrtValue? staticValue;
    Map<String, OrtValue>? outputs;

    try {
      // Create exact native input tensors: temporal [1, 6, 3] and static [1, 5]
      temporalValue = await OrtValue.fromList(temporal, [1, 6, 3]);
      staticValue = await OrtValue.fromList(staticFeatures, [1, 5]);

      final inputs = {
        _temporalInputName!: temporalValue,
        _staticInputName!: staticValue,
      };

      // Execute on-device forward pass
      outputs = await _session!.run(inputs);

      if (outputs.isEmpty) {
        throw StateError('ONNX forward pass returned empty outputs');
      }

      final outputTensor = outputs.values.first;
      final flattened = await outputTensor.asFlattenedList();

      return [
        (flattened[0] as num).toDouble(),
        (flattened[1] as num).toDouble(),
        (flattened[2] as num).toDouble(),
      ];
    } finally {
      // Memory Safety: explicitly dispose all allocated native tensors
      await temporalValue?.dispose();
      await staticValue?.dispose();
      if (outputs != null) {
        for (final out in outputs.values) {
          await out.dispose();
        }
      }
    }
  }

  @override
  Future<void> dispose() async {
    await _session?.close();
    _session = null;
    _temporalInputName = null;
    _staticInputName = null;
  }
}
