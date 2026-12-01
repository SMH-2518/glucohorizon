import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:neuro_cgm/calibration/baseline_calibrator.dart';
import 'package:neuro_cgm/inference/inference_engine.dart';
import 'package:neuro_cgm/models/forecast_state.dart';
import 'package:neuro_cgm/state/app_controller.dart';

class StubInferenceEngine implements InferenceEngine {
  List<double> nextProbs = [0.90, 0.05, 0.05];

  @override
  Future<void> init() async {}

  @override
  Future<List<double>> predict(Float32List temporal, Float32List staticFeatures) async {
    return nextProbs;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Clinical Safety & Controller Isolation Tests', () {
    test('1. Layer 1 Deterministic Overrides: 230 -> highNow, 65 -> lowNow even when ML disagrees', () async {
      final mockEngine = StubInferenceEngine();
      final controller = AppController(inferenceEngine: mockEngine, enableTimers: false);

      await controller.startManualTracking(initialCgm: 110.0);

      // Extreme hyperglycemia with ML saying low probHyper=0.20 -> MUST be highNow
      mockEngine.nextProbs = [0.75, 0.05, 0.20];
      await controller.submitManualReading(cgm: 230.0);
      expect(controller.latestForecast.status, equals(ClinicalStatus.highNow));
      expect(controller.historyEntries.first.status, equals(ClinicalStatus.highNow));

      // Extreme hypoglycemia with ML saying normal -> MUST be lowNow
      mockEngine.nextProbs = [0.95, 0.02, 0.03];
      await controller.submitManualReading(cgm: 65.0);
      expect(controller.latestForecast.status, equals(ClinicalStatus.lowNow));
      expect(controller.historyEntries.first.status, equals(ClinicalStatus.lowNow));

      controller.dispose();
    });

    test('2. Layer 2 Clinical Thresholds (NO argmax) + Hypo Priority Override', () {
      final baseline = BaselineCalibrator.buildGeneralBaseline(); // locked 0.55 / 0.55

      // [0.33, 0.34, 0.33] -> argmax would pick Hypo, but clinical threshold keeps inRange
      expect(
        AppController.evaluateClinicalStatus(
          currentCgm: 120.0,
          probHypo: 0.34,
          probHyper: 0.33,
          baseline: baseline,
        ),
        equals(ClinicalStatus.inRange),
      );

      expect(
        AppController.evaluateClinicalStatus(
          currentCgm: 105.0,
          probHypo: 0.56,
          probHyper: 0.34,
          baseline: baseline,
        ),
        equals(ClinicalStatus.lowRisk30m),
      );

      expect(
        AppController.evaluateClinicalStatus(
          currentCgm: 155.0,
          probHypo: 0.34,
          probHyper: 0.56,
          baseline: baseline,
        ),
        equals(ClinicalStatus.highRisk30m),
      );

      // Hypo takes priority over Hyper on simultaneous exceedance
      expect(
        AppController.evaluateClinicalStatus(
          currentCgm: 130.0,
          probHypo: 0.80,
          probHyper: 0.90,
          baseline: baseline,
        ),
        equals(ClinicalStatus.lowRisk30m),
      );
    });

    test('3. Single Source of Truth: Monitor and latest History status stay identical', () async {
      final mockEngine = StubInferenceEngine();
      final controller = AppController(inferenceEngine: mockEngine, enableTimers: false);

      await controller.startManualTracking(initialCgm: 110.0);

      final scenarios = [
        (120.0, [0.90, 0.05, 0.05], ClinicalStatus.inRange),
        (160.0, [0.30, 0.10, 0.60], ClinicalStatus.highRisk30m),
        (100.0, [0.20, 0.65, 0.15], ClinicalStatus.lowRisk30m),
        (205.0, [0.90, 0.05, 0.05], ClinicalStatus.highNow),
        (60.0, [0.90, 0.05, 0.05], ClinicalStatus.lowNow),
      ];

      for (final (cgm, probs, expectedStatus) in scenarios) {
        mockEngine.nextProbs = probs;
        await controller.submitManualReading(cgm: cgm);
        expect(controller.latestForecast.status, equals(expectedStatus));
        expect(controller.historyEntries.first.status, equals(controller.latestForecast.status));
      }

      controller.dispose();
    });

    test('4. Virtual CGM Fast-Forward 5s HTTP Polling & Clean Shutdown on Mode Switch', () async {
      final mockEngine = StubInferenceEngine();
      final controller = AppController(inferenceEngine: mockEngine, enableTimers: true);

      await controller.startVirtualCgmDevice(useSixtyDayHistory: false, port: 0);
      expect(controller.isVirtualServerRunning, isTrue);
      expect(controller.paceSeconds, equals(300));

      final initialTime = controller.latestForecast.timestamp;

      // Switch to Fast-Forward 5s
      await controller.setVirtualPace(5);
      expect(controller.paceSeconds, equals(5));
      expect(controller.secondsUntilNext, equals(5));

      // Wait ~5.6 seconds for a real HTTP poll triggered by the 5s Fast-Forward loop
      await Future<void>.delayed(const Duration(milliseconds: 5700));
      expect(controller.latestForecast.timestamp.isAfter(initialTime), isTrue,
          reason: 'Fast-Forward 5s mode must advance Virtual CGM and poll a newer reading over HTTP');

      // Switch cleanly to Manual mode -> must stop HTTP server & timers
      await controller.startManualTracking(initialCgm: 115.0);
      expect(controller.isVirtualServerRunning, isFalse);
      expect(controller.mode, equals(TrackingMode.manual));

      controller.dispose();
    });
  });
}
