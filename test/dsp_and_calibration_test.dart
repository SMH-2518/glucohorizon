import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuro_cgm/calibration/baseline_calibrator.dart';
import 'package:neuro_cgm/dsp/signal_processor.dart';
import 'package:neuro_cgm/inference/inference_engine.dart';
import 'package:neuro_cgm/models/cgm_tick.dart';
import 'package:neuro_cgm/virtual_device/virtual_cgm_server.dart';
import 'package:neuro_cgm/repositories/http_cgm_api_client.dart';

/// Mock engine whose predictions degrade sharply when `ISF` shifts away from `basalProxy` (~0.05),
/// allowing deterministic verification of F1 Dual-Guardrail rollback.
class GuardrailProbeEngine implements InferenceEngine {
  @override
  Future<void> init() async {}

  @override
  Future<List<double>> predict(Float32List temporal, Float32List staticFeatures) async {
    final double isf = staticFeatures[2];
    final double latestNormCgm = temporal[5 * 3 + 0];

    // If candidate ISF deviates > 0.15 from proxy (~0.05), deliberately emit bad false alerts
    if ((isf - 0.05).abs() > 0.15) {
      return [0.05, 0.90, 0.05];
    }

    // Accurate proxy behavior tied to standardized CGM signal
    if (latestNormCgm < -1.1) {
      return [0.10, 0.85, 0.05];
    } else if (latestNormCgm > 0.75) {
      return [0.10, 0.05, 0.85];
    }
    return [0.90, 0.05, 0.05];
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('DSP, Sustained Skew & 60-Day Baseline Calibration Tests', () {
    test('1. Savitzky-Golay constant signal parity (110.0 stays within 1e-3)', () {
      final flat = List<double>.filled(20, 110.0);
      final smoothed = SignalProcessor.applySavgolFilter(flat);
      for (final val in smoothed) {
        expect((val - 110.0).abs(), lessThan(1e-3));
      }
    });

    test('2. Exact recursive EMA (adjust=False) decay for IOB (12) and COB (18) within 1e-5', () {
      const bolus = 5.0;
      final bolusInputs = [bolus, ...List<double>.filled(24, 0.0)];
      final iob = SignalProcessor.computeEma(bolusInputs, SignalProcessor.alphaIob);
      for (final k in [1, 12, 24]) {
        final expected = bolus * SignalProcessor.alphaIob * math.pow(1.0 - SignalProcessor.alphaIob, k);
        expect((iob[k] - expected).abs(), lessThan(1e-5));
      }

      const carbs = 60.0;
      final carbInputs = [carbs, ...List<double>.filled(24, 0.0)];
      final cob = SignalProcessor.computeEma(carbInputs, SignalProcessor.alphaCob);
      for (final k in [1, 12, 24]) {
        final expected = carbs * SignalProcessor.alphaCob * math.pow(1.0 - SignalProcessor.alphaCob, k);
        expect((cob[k] - expected).abs(), lessThan(1e-5));
      }
    });

    test('3. Bounded 48-tick ring buffer cap after 500 ticks', () {
      final dsp = SignalProcessor();
      final baseline = BaselineCalibrator.buildGeneralBaseline();
      final t0 = DateTime(2026, 12, 1, 0, 0);

      for (int i = 0; i < 500; i++) {
        dsp.processTick(
          CGMTick(
            timestamp: t0.add(Duration(minutes: i * 5)),
            cgm: 110.0 + (i % 15),
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
          baseline: baseline,
        );
      }
      expect(dsp.bufferCount, equals(48));
    });

    test('4. Sustained Hyper/Hypo Invariance: 230 stays >= +1.8, 65 stays <= -1.5 (never 0.0)', () {
      final dsp = SignalProcessor();
      final baseline = BaselineCalibrator.buildGeneralBaseline(); // mean=140, std=45
      final t0 = DateTime(2026, 12, 1, 8, 0);

      ProcessedFrame? hyperFrame;
      for (int i = 0; i < 48; i++) {
        hyperFrame = dsp.processTick(
          CGMTick(
            timestamp: t0.add(Duration(minutes: i * 5)),
            cgm: 230.0,
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
          baseline: baseline,
        );
      }
      for (int s = 0; s < 6; s++) {
        expect(hyperFrame!.temporalTensor[s * 3], greaterThanOrEqualTo(1.8));
      }

      dsp.clear();
      ProcessedFrame? hypoFrame;
      for (int i = 0; i < 48; i++) {
        hypoFrame = dsp.processTick(
          CGMTick(
            timestamp: t0.add(Duration(minutes: i * 5)),
            cgm: 65.0,
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
          baseline: baseline,
        );
      }
      for (int s = 0; s < 6; s++) {
        expect(hypoFrame!.temporalTensor[s * 3], lessThanOrEqualTo(-1.5));
      }
    });

    test('5. General Patient Baseline silently primes buffer so 1st manual tick runs inference with finite tensors', () {
      final dsp = SignalProcessor();
      final baseline = BaselineCalibrator.buildGeneralBaseline();
      final primer = BaselineCalibrator.buildNeutralPrimerTicks(110.0);
      dsp.seedWindow(primer, baseline: baseline);

      final firstManualFrame = dsp.processTick(
        CGMTick(timestamp: DateTime.now(), cgm: 155.0, bolus: 0.0, carbs: 30.0, basal: 1.0),
        baseline: baseline,
      );

      expect(firstManualFrame.isReady, isTrue);
      for (final v in firstManualFrame.temporalTensor) {
        expect(v.isFinite, isTrue);
      }
      for (final v in firstManualFrame.staticTensor) {
        expect(v.isFinite, isTrue);
      }
    });

    test('6. 60-Day Calibration extracts stats & F1 Dual-Guardrail rejects degrading candidate ISF', () async {
      final server = VirtualCgmServer();
      await server.start(port: 0);
      try {
        final api = HttpCgmApiClient();
        final history = await api.fetchHistory(baseUrl: server.baseUrl, apiKey: server.apiKey, days: 60);
        expect(history.length, equals(17280));

        final engine = GuardrailProbeEngine();
        final calibrated = await BaselineCalibrator.calibrateFromHistory(history, engine);

        expect(calibrated.cgmMean, inInclusiveRange(125.0, 165.0));
        expect(calibrated.cgmStd, inInclusiveRange(20.0, 60.0));
        expect(calibrated.historyDaysSynced, equals(60));
        // Basal is 1.05 -> basalProxy = 0.05. Guardrail must reject +-0.2..0.6 deviations!
        expect((calibrated.internalIsf - 0.05).abs(), lessThan(1e-3));
      } finally {
        await server.stop();
      }
    });
  });
}
