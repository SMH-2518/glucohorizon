import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:neuro_cgm/models/cgm_tick.dart';
import 'package:neuro_cgm/models/prediction_result.dart';
import 'package:neuro_cgm/repositories/cgm_repository.dart';
import 'package:neuro_cgm/repositories/dummy_cgm_service.dart';
import 'package:neuro_cgm/state/cgm_controller.dart';
import 'package:neuro_cgm/inference/inference_engine.dart';
import 'package:neuro_cgm/dsp/signal_processor.dart';

class MockInferenceEngine implements InferenceEngine {
  List<double> nextProbabilities = [0.80, 0.10, 0.10];
  int predictCallCount = 0;
  Float32List? lastTemporalTensor;
  Float32List? lastStaticTensor;

  @override
  Future<void> init() async {}

  @override
  Future<List<double>> predict(Float32List temporal, Float32List staticFeatures) async {
    predictCallCount++;
    lastTemporalTensor = temporal;
    lastStaticTensor = staticFeatures;
    return nextProbabilities;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Clinical Threshold, Override & Simulator Tests', () {
    test('1. Anti-Argmax Proof: [0.33, 0.34, 0.33] classifies as RiskStatus.normal', () {
      final status = CgmController.classifyProbabilities(0.33, 0.34, 0.33);
      expect(status, equals(RiskStatus.normal), reason: 'Argmax must NOT be used');
    });

    test('2. Exact Threshold Boundaries: Default (0.55/0.55) and Strict (0.77/0.81)', () {
      // Default balanced boundaries (0.55 / 0.55)
      expect(
        CgmController.classifyProbabilities(0.40, 0.549, 0.051),
        equals(RiskStatus.normal),
      );
      expect(
        CgmController.classifyProbabilities(0.40, 0.550, 0.050),
        equals(RiskStatus.hypoRisk),
      );
      expect(
        CgmController.classifyProbabilities(0.40, 0.051, 0.549),
        equals(RiskStatus.normal),
      );
      expect(
        CgmController.classifyProbabilities(0.40, 0.050, 0.550),
        equals(RiskStatus.hyperRisk),
      );

      // Strict outlier boundaries (0.77 / 0.81)
      expect(
        CgmController.classifyProbabilities(0.10, 0.769, 0.131, hypoThreshold: 0.77, hyperThreshold: 0.81),
        equals(RiskStatus.normal),
      );
      expect(
        CgmController.classifyProbabilities(0.10, 0.770, 0.130, hypoThreshold: 0.77, hyperThreshold: 0.81),
        equals(RiskStatus.hypoRisk),
      );
      expect(
        CgmController.classifyProbabilities(0.10, 0.090, 0.809, hypoThreshold: 0.77, hyperThreshold: 0.81),
        equals(RiskStatus.normal),
      );
      expect(
        CgmController.classifyProbabilities(0.10, 0.090, 0.810, hypoThreshold: 0.77, hyperThreshold: 0.81),
        equals(RiskStatus.hyperRisk),
      );
    });

    test('3. Hypo Overrides Hyper: [0.01, 0.80, 0.90] must classify as RiskStatus.hypoRisk', () {
      final status = CgmController.classifyProbabilities(0.01, 0.80, 0.90);
      expect(status, equals(RiskStatus.hypoRisk), reason: 'Hypo must take clinical precedence over Hyper');
    });

    test('4. Physiological Consistency of Dummy Simulator', () async {
      final simulator = DummyCgmService();

      // Test Bolus Depression
      simulator.injectBolus(4.0);
      CGMTick? lastTick;
      double initialGlucose = simulator.currentGlucose;

      simulator.tickStream.listen((tick) {
        lastTick = tick;
      });

      for (int i = 0; i < 10; i++) {
        simulator.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 10));

      expect(lastTick, isNotNull);
      expect(lastTick!.cgm, lessThan(initialGlucose - 15.0), reason: 'Glucose must drop significantly after 4U bolus');

      // Test Carbs Surge
      final simulatorCarbs = DummyCgmService();
      double initialCarbGlucose = simulatorCarbs.currentGlucose;
      CGMTick? lastCarbTick;

      simulatorCarbs.tickStream.listen((tick) {
        lastCarbTick = tick;
      });

      simulatorCarbs.injectCarbs(60.0);
      for (int i = 0; i < 10; i++) {
        simulatorCarbs.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 10));

      expect(lastCarbTick, isNotNull);
      expect(lastCarbTick!.cgm, greaterThan(initialCarbGlucose + 20.0), reason: 'Glucose must surge after 60g carbs');

      simulator.dispose();
      simulatorCarbs.dispose();
    });

    test('5. Warm-up State in Controller: After only 2 stepNow calls, controller stays warmingUp and never calls predict()', () async {
      final mockEngine = MockInferenceEngine();
      mockEngine.nextProbabilities = [0.0, 0.99, 0.01];

      final repo = DummyCgmService();
      final controller = CgmController(
        repository: repo,
        signalProcessor: SignalProcessor(),
        inferenceEngine: mockEngine,
      );

      // Only 2 steps triggered
      controller.stepNow();
      controller.stepNow();

      // Allow microtasks to complete
      await Future.delayed(const Duration(milliseconds: 50));

      expect(controller.latestResult.status, equals(RiskStatus.warmingUp));
      expect(mockEngine.predictCallCount, equals(0), reason: 'predict() must NEVER be called before 11 warm-up ticks');

      controller.dispose();
    });

    test('6. Mode Isolation & Buffer Hygiene: switching modes cancels timers, clears buffer, and enforces zero cross-contamination', () async {
      final mockEngine = MockInferenceEngine();
      final controller = CgmController(
        signalProcessor: SignalProcessor(),
        inferenceEngine: mockEngine,
        initialMode: DataSourceMode.inbuiltSimulator,
      );

      // Push 15 ticks in simulator mode
      for (int i = 0; i < 15; i++) {
        controller.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 50));
      expect(controller.bufferCount, equals(15));

      // Switch to manualInput -> must clear buffer immediately
      await controller.setDataSourceMode(DataSourceMode.manualInput);
      expect(controller.bufferCount, equals(0), reason: 'Buffer must reset to 0 upon switching to manual mode');
      expect(controller.dataSourceMode, equals(DataSourceMode.manualInput));

      // Wait briefly to confirm zero stray simulator ticks arrive
      await Future.delayed(const Duration(milliseconds: 100));
      expect(controller.bufferCount, equals(0), reason: 'Zero automatic ticks should arrive when manual mode is active');

      // Switch to deviceApi -> must maintain 0 buffer and disconnected status
      await controller.setDataSourceMode(DataSourceMode.deviceApi);
      expect(controller.bufferCount, equals(0));
      expect(controller.dataSourceMode, equals(DataSourceMode.deviceApi));
      expect(controller.isBleConnected, isFalse);
      expect(controller.bleConnectionState, equals(DeviceConnectionState.disconnected));
      expect(controller.latestResult.status, equals(RiskStatus.disconnected));

      controller.dispose();
    });

    test('7. Separate Carb/Bolus Queue Merging: staged intake merges cleanly into next tick and resets queue', () async {
      final mockEngine = MockInferenceEngine();
      final controller = CgmController(
        signalProcessor: SignalProcessor(),
        inferenceEngine: mockEngine,
        initialMode: DataSourceMode.inbuiltSimulator,
      );

      // Seed 10 baseline ticks
      for (int i = 0; i < 10; i++) {
        controller.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 30));

      // Stage meal and insulin dose
      controller.queueMealAndInsulin(carbs: 45.0, bolus: 3.0);
      expect(controller.pendingCarbs, equals(45.0));
      expect(controller.pendingBolus, equals(3.0));

      // Step now to emit tick
      controller.stepNow();
      await Future.delayed(const Duration(milliseconds: 50));

      final lastTick = controller.currentBuffer.last;
      expect(lastTick.carbs, equals(45.0), reason: 'Next tick must carry exact queued carbs');
      expect(lastTick.bolus, equals(3.0), reason: 'Next tick must carry exact queued bolus');
      expect(controller.latestResult.currentCob, greaterThan(0.0));
      expect(controller.latestResult.currentIob, greaterThan(0.0));
      expect(controller.pendingCarbs, equals(0.0), reason: 'Pending carbs must reset to 0 after step');
      expect(controller.pendingBolus, equals(0.0), reason: 'Pending bolus must reset to 0 after step');

      controller.dispose();
    });

    test('8. Pure Manual Input & 11-Tick Seeding: seeding fills FIR window, manual ticks invoke inference, invalid inputs are rejected', () async {
      final mockEngine = MockInferenceEngine();
      final controller = CgmController(
        signalProcessor: SignalProcessor(),
        inferenceEngine: mockEngine,
        initialMode: DataSourceMode.manualInput,
      );

      expect(controller.bufferCount, equals(0));

      // Seed 11 normal ticks
      await controller.seedNormalTicks(110.0);
      await Future.delayed(const Duration(milliseconds: 30));

      expect(controller.bufferCount, equals(11));
      expect(controller.latestFrame?.isReady, isTrue);
      expect(controller.latestResult.status, equals(RiskStatus.normal));
      expect(mockEngine.predictCallCount, greaterThanOrEqualTo(1));

      // Submit 12th manual tick
      await controller.submitManualTick(
        cgm: 85.0,
        carbs: 0.0,
        bolus: 4.0,
        basal: 1.0,
      );
      await Future.delayed(const Duration(milliseconds: 30));

      expect(controller.bufferCount, equals(12));
      expect(controller.latestResult.currentCgm, equals(85.0));
      expect(controller.latestResult.currentIob, greaterThan(0.0));

      // Verify tensors are valid and non-NaN
      expect(mockEngine.lastTemporalTensor, isNotNull);
      expect(mockEngine.lastStaticTensor, isNotNull);
      for (final val in mockEngine.lastTemporalTensor!) {
        expect(val.isNaN, isFalse);
        expect(val.isInfinite, isFalse);
      }
      for (final val in mockEngine.lastStaticTensor!) {
        expect(val.isNaN, isFalse);
        expect(val.isInfinite, isFalse);
      }

      // Assert invalid inputs throw ArgumentError without corrupting buffer
      expect(
        () => controller.submitManualTick(cgm: -10.0, carbs: 0.0, bolus: 0.0, basal: 1.0),
        throwsArgumentError,
      );
      expect(
        () => controller.submitManualTick(cgm: 900.0, carbs: 0.0, bolus: 0.0, basal: 1.0),
        throwsArgumentError,
      );
      expect(
        () => controller.submitManualTick(cgm: 100.0, carbs: -5.0, bolus: 0.0, basal: 1.0),
        throwsArgumentError,
      );
      expect(
        () => controller.submitManualTick(cgm: 100.0, carbs: 0.0, bolus: 40.0, basal: 1.0),
        throwsArgumentError,
      );
      expect(controller.bufferCount, equals(12), reason: 'Invalid inputs must not corrupt buffer count');

      controller.dispose();
    });

    test('9. Physiological Risk Scenarios: induceHypoCrash drops glucose < 80 mg/dL, induceHyperSpike climbs > 180 mg/dL', () async {
      // 1. Test Hypo Crash
      final hypoSim = DummyCgmService();
      final hypoProcessor = SignalProcessor();
      ProcessedFrame? lastHypoFrame;
      double minVelocity = 0.0;

      hypoSim.tickStream.listen((tick) {
        lastHypoFrame = hypoProcessor.processTick(tick);
        if (lastHypoFrame != null && lastHypoFrame!.velocity < minVelocity) {
          minVelocity = lastHypoFrame!.velocity;
        }
      });

      // Warm up with 5 baseline ticks
      for (int i = 0; i < 5; i++) {
        hypoSim.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 10));

      // Trigger Hypo Crash
      hypoSim.triggerScenario(SimScenario.induceHypoCrash);
      for (int i = 0; i < 12; i++) {
        hypoSim.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 30));

      expect(hypoSim.currentGlucose, lessThan(80.0), reason: 'Hypo crash scenario must physically drop glucose below 80 mg/dL');
      expect(minVelocity, lessThan(0.0), reason: 'Hypo crash must show negative velocity');
      expect(lastHypoFrame, isNotNull);

      // 2. Test Hyper Spike
      final hyperSim = DummyCgmService();
      final hyperProcessor = SignalProcessor();
      ProcessedFrame? lastHyperFrame;
      double maxVelocity = 0.0;

      hyperSim.tickStream.listen((tick) {
        lastHyperFrame = hyperProcessor.processTick(tick);
        if (lastHyperFrame != null && lastHyperFrame!.velocity > maxVelocity) {
          maxVelocity = lastHyperFrame!.velocity;
        }
      });

      // Warm up with 5 baseline ticks
      for (int i = 0; i < 5; i++) {
        hyperSim.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 10));

      // Trigger Hyper Spike
      hyperSim.triggerScenario(SimScenario.induceHyperSpike);
      for (int i = 0; i < 12; i++) {
        hyperSim.stepNow();
      }
      await Future.delayed(const Duration(milliseconds: 30));

      expect(hyperSim.currentGlucose, greaterThan(180.0), reason: 'Hyper spike scenario must physically drive glucose above 180 mg/dL');
      expect(maxVelocity, greaterThan(0.0), reason: 'Hyper spike must show positive velocity');
      expect(lastHyperFrame, isNotNull);

      hypoSim.dispose();
      hyperSim.dispose();
    });

    test('10. Deterministic Clinical Guardrails, Configurable Thresholds & Single Status Source Consistency', () async {
      final mockEngine = MockInferenceEngine();
      final controller = CgmController(
        signalProcessor: SignalProcessor(),
        inferenceEngine: mockEngine,
        initialMode: DataSourceMode.manualInput,
        enableCountdownTimer: false,
      );

      // 1. Seed 11 normal ticks at 110.0 mg/dL
      mockEngine.nextProbabilities = [0.90, 0.05, 0.05];
      await controller.seedNormalTicks(110.0);
      expect(controller.latestResult.status, equals(RiskStatus.normal));
      expect(controller.recentLogEntries.first.status, equals(controller.latestResult.status));

      // 2. Push cgm = 230.0 mg/dL even when ONNX outputs only probHyper = 0.60 -> MUST be activeHyper
      mockEngine.nextProbabilities = [0.35, 0.05, 0.60];
      await controller.submitManualTick(cgm: 230.0, carbs: 0.0, bolus: 0.0, basal: 1.0);
      expect(controller.latestResult.status, equals(RiskStatus.activeHyper),
          reason: 'CGM > 180 must ALWAYS trigger RiskStatus.activeHyper regardless of ML output');
      expect(controller.recentLogEntries.first.status, equals(controller.latestResult.status));

      // 3. Push cgm = 65.0 mg/dL even when ONNX outputs probNormal = 0.98 -> MUST be activeHypo
      mockEngine.nextProbabilities = [0.98, 0.01, 0.01];
      await controller.submitManualTick(cgm: 65.0, carbs: 0.0, bolus: 0.0, basal: 1.0);
      expect(controller.latestResult.status, equals(RiskStatus.activeHypo),
          reason: 'CGM < 70 must ALWAYS trigger RiskStatus.activeHypo regardless of ML output');
      expect(controller.recentLogEntries.first.status, equals(controller.latestResult.status));

      // 4. Push cgm = 165.0 with probHyper = 0.60 -> hyperRisk at 0.55 default, normal when switched to 0.81 strict
      mockEngine.nextProbabilities = [0.35, 0.05, 0.60];
      await controller.submitManualTick(cgm: 165.0, carbs: 0.0, bolus: 0.0, basal: 1.0);
      expect(controller.hypoThreshold, equals(0.55));
      expect(controller.hyperThreshold, equals(0.55));
      expect(controller.latestResult.status, equals(RiskStatus.hyperRisk),
          reason: 'probHyper 0.60 >= 0.55 default must trigger hyperRisk');
      expect(controller.recentLogEntries.first.status, equals(controller.latestResult.status));

      // Switch to strict thresholds (0.77 / 0.81) -> immediately resolves to normal without argmax
      await controller.updateThresholds(hypoThreshold: 0.77, hyperThreshold: 0.81);
      expect(controller.latestResult.status, equals(RiskStatus.normal),
          reason: 'probHyper 0.60 < 0.81 strict threshold must resolve to normal (no argmax)');
      expect(controller.recentLogEntries.first.status, equals(controller.latestResult.status),
          reason: 'Monitor status and latest Log history entry must remain a single source of truth');

      controller.dispose();
    });
  });
}
