import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:neuro_cgm/dsp/signal_processor.dart';
import 'package:neuro_cgm/models/cgm_tick.dart';

void main() {
  group('Brutal DSP Mathematical Unit Tests', () {
    late SignalProcessor processor;

    setUp(() {
      processor = SignalProcessor();
    });

    test('1. Warm-up Guardrail: isReady == false for ticks 1..10, true at tick 11', () {
      final baseTime = DateTime(2026, 11, 21, 12, 0);

      for (int i = 1; i <= 10; i++) {
        final tick = CGMTick(
          timestamp: baseTime.add(Duration(minutes: i * 5)),
          // Extreme drop at tick 2 to test that guardrail prevents false alerts
          cgm: (i == 2) ? 50.0 : 115.0,
          bolus: 0.0,
          carbs: 0.0,
          basal: 1.0,
        );
        final frame = processor.processTick(tick);
        expect(frame.isReady, isFalse, reason: 'Tick $i must be not ready');
        expect(frame.bufferCount, equals(i));
      }

      // Tick 11 must trigger ready state
      final tick11 = CGMTick(
        timestamp: baseTime.add(const Duration(minutes: 55)),
        cgm: 115.0,
        bolus: 0.0,
        carbs: 0.0,
        basal: 1.0,
      );
      final frame11 = processor.processTick(tick11);
      expect(frame11.isReady, isTrue, reason: 'Tick 11 must be ready');
      expect(frame11.bufferCount, equals(11));
    });

    test('2. O(1) Ring Buffer Cap: 500 ticks strictly capped at 48 with zero leak', () {
      final baseTime = DateTime(2026, 11, 21, 0, 0);

      for (int i = 0; i < 500; i++) {
        processor.processTick(
          CGMTick(
            timestamp: baseTime.add(Duration(minutes: i * 5)),
            cgm: 100.0 + (i % 20),
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
        );
      }

      expect(processor.bufferCount, equals(48));
      expect(processor.currentBuffer.length, equals(48));
    });

    test('3. Savitzky-Golay Constant-Signal Parity: 20 flat ticks equal 110.0 within 1e-3', () {
      final constantSeries = List<double>.filled(20, 110.0);
      final smoothed = SignalProcessor.applySavgolFilter(constantSeries);

      expect(smoothed.length, equals(20));
      for (int i = 0; i < smoothed.length; i++) {
        expect(
          (smoothed[i] - 110.0).abs(),
          lessThan(1e-3),
          reason: 'Index $i smoothed value ${smoothed[i]} diverged from 110.0',
        );
      }
    });

    test('4. Exact EMA Pharmacokinetics matches analytical val * alpha * (1 - alpha)^k', () {
      const double bolusAmount = 5.0;
      final bolusInputs = [bolusAmount, ...List<double>.filled(24, 0.0)];

      final alphaIob = SignalProcessor.alphaIob;
      final iobSeries = SignalProcessor.computeEma(bolusInputs, alphaIob);

      // Check ticks 1, 12, and 24 against exact analytical decay
      for (final k in [1, 12, 24]) {
        final expected = bolusAmount * alphaIob * math.pow(1.0 - alphaIob, k);
        expect(
          (iobSeries[k] - expected).abs(),
          lessThan(1e-5),
          reason: 'IOB tick $k mismatch: ${iobSeries[k]} vs expected $expected',
        );
      }

      // Repeat for COB (halflife = 18)
      const double carbsAmount = 60.0;
      final carbsInputs = [carbsAmount, ...List<double>.filled(24, 0.0)];
      final alphaCob = SignalProcessor.alphaCob;
      final cobSeries = SignalProcessor.computeEma(carbsInputs, alphaCob);

      for (final k in [1, 12, 24]) {
        final expected = carbsAmount * alphaCob * math.pow(1.0 - alphaCob, k);
        expect(
          (cobSeries[k] - expected).abs(),
          lessThan(1e-5),
          reason: 'COB tick $k mismatch: ${cobSeries[k]} vs expected $expected',
        );
      }
    });

    test('5. Baseline Normalization Floor & Clipping: No NaN/Inf, std floors enforced, and all clamped to [-5.0, 5.0]', () {
      final baseTime = DateTime(2026, 11, 21, 12, 0);

      // Feed 20 perfectly flat ticks with zero-std passed explicitly to verify floor [5.0, 0.1, 1.0]
      ProcessedFrame? frame;
      for (int i = 0; i < 20; i++) {
        frame = processor.processTick(
          CGMTick(
            timestamp: baseTime.add(Duration(minutes: i * 5)),
            cgm: 140.0,
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
          baselineCgmMean: 140.0,
          baselineCgmStd: 0.0,
          baselineIobMean: 0.0,
          baselineIobStd: 0.0,
          baselineCobMean: 0.0,
          baselineCobStd: 0.0,
        );
      }

      expect(frame!.isReady, isTrue);
      expect(frame.temporalTensor.length, equals(18));
      for (int i = 0; i < frame.temporalTensor.length; i++) {
        final val = frame.temporalTensor[i];
        expect(val.isNaN, isFalse, reason: 'Index $i is NaN');
        expect(val.isInfinite, isFalse, reason: 'Index $i is Infinite');
        expect(val.abs(), lessThan(1e-5), reason: 'Index $i should be ~0.0 when signal equals baseline mean');
      }

      // Feed an extreme outlier tick (9999.0 mg/dL) -> must clamp cleanly to [-5.0, 5.0]
      final outlierFrame = processor.processTick(
        CGMTick(
          timestamp: baseTime.add(const Duration(minutes: 105)),
          cgm: 9999.0,
          bolus: 100.0,
          carbs: 500.0,
          basal: 1.0,
        ),
      );

      for (int i = 0; i < outlierFrame.temporalTensor.length; i++) {
        final val = outlierFrame.temporalTensor[i];
        expect(val >= -5.0 && val <= 5.0, isTrue, reason: 'Index $i value $val exceeded [-5, 5]');
      }
    });

    test('7. Sustained Hyper/Hypo Invariance: 48-tick flatlines preserve true positive/negative baseline signal', () {
      final baseTime = DateTime(2026, 11, 21, 8, 0);

      // Push 48 consecutive ticks at 230.0 mg/dL -> (230 - 140) / 45 = +2.0 (must NOT collapse to 0.0)
      ProcessedFrame? hyperFrame;
      for (int i = 0; i < 48; i++) {
        hyperFrame = processor.processTick(
          CGMTick(
            timestamp: baseTime.add(Duration(minutes: i * 5)),
            cgm: 230.0,
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
        );
      }
      expect(hyperFrame!.isReady, isTrue);
      for (int step = 0; step < SignalProcessor.pastSteps; step++) {
        final normCgm = hyperFrame.temporalTensor[step * 3];
        expect(normCgm, greaterThanOrEqualTo(1.8), reason: 'Step $step hyper z-score collapsed: $normCgm');
        expect((normCgm - 2.0).abs(), lessThan(1e-3), reason: 'Expected +2.0 for 230 mg/dL baseline');
      }

      // Reset and push 48 consecutive ticks at 65.0 mg/dL -> (65 - 140) / 45 = -1.667
      processor.clear();
      ProcessedFrame? hypoFrame;
      for (int i = 0; i < 48; i++) {
        hypoFrame = processor.processTick(
          CGMTick(
            timestamp: baseTime.add(Duration(minutes: i * 5)),
            cgm: 65.0,
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
        );
      }
      expect(hypoFrame!.isReady, isTrue);
      for (int step = 0; step < SignalProcessor.pastSteps; step++) {
        final normCgm = hypoFrame.temporalTensor[step * 3];
        expect(normCgm, lessThanOrEqualTo(-1.5), reason: 'Step $step hypo z-score collapsed: $normCgm');
        expect((normCgm - (-75.0 / 45.0)).abs(), lessThan(1e-3), reason: 'Expected -1.667 for 65 mg/dL baseline');
      }
    });

    test('6. Tensor Shapes & Static Encoding: exact length and normalized values', () {
      final baseTime = DateTime(2026, 11, 21, 0, 0); // Hour 0
      ProcessedFrame? frame;

      for (int i = 0; i < 15; i++) {
        frame = processor.processTick(
          CGMTick(
            timestamp: baseTime.add(Duration(minutes: i * 5)),
            cgm: 110.0 + (i * 1.5),
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
          age: 22.0,
          bmi: 22.0,
          calibratedIsf: -0.950,
        );
      }

      expect(frame!.temporalTensor.length, equals(18));
      expect(frame.staticTensor.length, equals(5));

      // Age: (22 - 40) / 15 = -18 / 15 = -1.2
      expect((frame.staticTensor[0] - (-1.2)).abs(), lessThan(1e-5));
      // BMI: (22 - 25) / 5 = -3 / 5 = -0.6
      expect((frame.staticTensor[1] - (-0.6)).abs(), lessThan(1e-5));
      // ISF: -0.950
      expect((frame.staticTensor[2] - (-0.950)).abs(), lessThan(1e-5));

      // Test Sin/Cos at hours 0, 6, 12, 18
      final hours = [0.0, 6.0, 12.0, 18.0];
      for (final h in hours) {
        final testTime = DateTime(2026, 11, 21, h.toInt(), 0);
        final f = processor.processTick(
          CGMTick(
            timestamp: testTime,
            cgm: 115.0,
            bolus: 0.0,
            carbs: 0.0,
            basal: 1.0,
          ),
        );
        final expectedSin = math.sin(2.0 * math.pi * h / 24.0);
        final expectedCos = math.cos(2.0 * math.pi * h / 24.0);
        expect((f.staticTensor[3] - expectedSin).abs(), lessThan(1e-5));
        expect((f.staticTensor[4] - expectedCos).abs(), lessThan(1e-5));
      }
    });
  });
}
