import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:neuro_cgm/dsp/signal_processor.dart';
import 'package:neuro_cgm/inference/inference_engine.dart';
import 'package:neuro_cgm/models/cgm_tick.dart';
import 'package:neuro_cgm/repositories/cgm_repository.dart';
import 'package:neuro_cgm/state/cgm_controller.dart';
import 'package:neuro_cgm/ui/dashboard_screen.dart';

class MockInferenceEngine implements InferenceEngine {
  List<double> nextProbs = [0.90, 0.05, 0.05];

  @override
  Future<void> init() async {}

  @override
  Future<List<double>> predict(Float32List temporalTensor, Float32List staticTensor) async {
    return nextProbs;
  }

  @override
  Future<void> dispose() async {}
}

class MockCgmRepository implements CGMRepository {
  final StreamController<CGMTick> _controller = StreamController<CGMTick>.broadcast();
  PollingMode _mode = PollingMode.edgeBattery;
  double _cgm = 115.0;

  @override
  Stream<CGMTick> get tickStream => _controller.stream;

  PollingMode get mode => _mode;

  @override
  void setMode(PollingMode mode) {
    _mode = mode;
  }

  @override
  void stepNow() {
    _controller.add(
      CGMTick(
        timestamp: DateTime.now(),
        cgm: _cgm,
        bolus: 0.0,
        carbs: 0.0,
        basal: 1.0,
      ),
    );
  }

  void emitTick(double cgm) {
    _cgm = cgm;
    _controller.add(
      CGMTick(
        timestamp: DateTime.now(),
        cgm: cgm,
        bolus: 0.0,
        carbs: 0.0,
        basal: 1.0,
      ),
    );
  }

  @override
  void injectBolus(double units) {}

  @override
  void injectCarbs(double grams) {}

  @override
  void dispose() {
    _controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Cyber-Medical UI Dashboard Responsive & State Widget Tests', () {
    late MockCgmRepository mockRepo;
    late MockInferenceEngine mockInference;
    late SignalProcessor processor;
    late CgmController controller;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockCgmRepository();
      mockInference = MockInferenceEngine();
      processor = SignalProcessor();
      controller = CgmController(
        repository: mockRepo,
        signalProcessor: processor,
        inferenceEngine: mockInference,
        enableCountdownTimer: false,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    testWidgets('1. Architectural Constraint: NO default AppBar widget in tree', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pump();

      // Strict requirement: Assert NO standard AppBar widget exists
      expect(find.byType(AppBar), findsNothing);
    });

    testWidgets('2. Zero RenderFlex Overflows across 360x780 (Budget Android) across all 3 tabs', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool hasOverflowError = false;
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        if (details.toString().contains('A RenderFlex overflowed')) {
          hasOverflowError = true;
        }
        originalOnError?.call(details);
      };

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0: Monitor
      expect(hasOverflowError, isFalse, reason: 'Must not have RenderFlex overflow on Monitor Tab (360x780)');

      // Tab 1: Log
      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pumpAndSettle();
      expect(hasOverflowError, isFalse, reason: 'Must not have RenderFlex overflow on Log Tab (360x780)');

      // Tab 2: Source
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pumpAndSettle();
      expect(hasOverflowError, isFalse, reason: 'Must not have RenderFlex overflow on Source Tab (360x780)');
    });

    testWidgets('3. Zero RenderFlex Overflows across 412x915 (Modern Flagship) across all 3 tabs', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool hasOverflowError = false;
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        if (details.toString().contains('A RenderFlex overflowed')) {
          hasOverflowError = true;
        }
        originalOnError?.call(details);
      };

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0: Monitor
      expect(hasOverflowError, isFalse, reason: 'Must not have RenderFlex overflow on Monitor Tab (412x915)');

      // Tab 1: Log
      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pumpAndSettle();
      expect(hasOverflowError, isFalse, reason: 'Must not have RenderFlex overflow on Log Tab (412x915)');

      // Tab 2: Source
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pumpAndSettle();
      expect(hasOverflowError, isFalse, reason: 'Must not have RenderFlex overflow on Source Tab (412x915)');
    });

    testWidgets('4. All Required Clinical Labels and Micro-metrics Render', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Verify header chips & telemetry section titles
      expect(find.text('PREDICTION HORIZON: NEXT 30 MINUTES'), findsOneWidget);
      expect(find.text('CURRENT GLUCOSE'), findsOneWidget);
      expect(find.text('TREND VELOCITY'), findsOneWidget);
      expect(find.text('CGM TELEMETRY HISTORY'), findsOneWidget);
      expect(find.text('PHARMACOKINETICS & ACTIVE METABOLITES'), findsOneWidget);
      expect(find.text('INSULIN ON BOARD (IOB)'), findsOneWidget);
      expect(find.text('CARBS ON BOARD (COB)'), findsOneWidget);
      expect(find.text('5-Min (Edge Battery)'), findsOneWidget);
      expect(find.text('5-Sec Demo'), findsOneWidget);
      expect(find.text('Step Now'), findsOneWidget);
    });

    testWidgets('5. Dynamic State Transitions: Warming Up -> Normal -> Hypo Risk -> Hyper Risk -> Active Hypo -> Active Hyper', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Initial state: WARMING UP (0 ticks)
      expect(find.text('WARMING UP'), findsOneWidget);
      expect(find.text('Collecting baseline telemetry (11 readings required).'), findsOneWidget);

      // Push 11 ticks to satisfy warm-up guardrail with normal predictions
      mockInference.nextProbs = [0.95, 0.02, 0.03]; // Normal
      for (int i = 0; i < 11; i++) {
        mockRepo.emitTick(110.0);
      }
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();

      expect(find.text('NORMAL'), findsOneWidget);
      expect(find.text('Euglycemic state projected across 30-min window.'), findsOneWidget);

      // Trigger Predictive Hypo Risk during normoglycemia (105 mg/dL, probHypo >= 0.55)
      mockInference.nextProbs = [0.10, 0.85, 0.05];
      mockRepo.emitTick(105.0);
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();

      expect(find.text('HYPO RISK'), findsOneWidget);
      expect(find.text('Predicted drop below 70 mg/dL within next 30 minutes.'), findsOneWidget);

      // Trigger Predictive Hyper Risk during normoglycemia (155 mg/dL, probHyper >= 0.55)
      mockInference.nextProbs = [0.05, 0.05, 0.90];
      mockRepo.emitTick(155.0);
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();

      expect(find.text('HYPER RISK'), findsOneWidget);
      expect(find.text('Predicted spike above 180 mg/dL within next 30 minutes.'), findsOneWidget);

      // Trigger Active Hypo Guardrail (< 70 mg/dL even if ML says Normal)
      mockInference.nextProbs = [0.95, 0.03, 0.02];
      mockRepo.emitTick(65.0);
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();

      expect(find.text('ACTIVE HYPO'), findsOneWidget);
      expect(find.text('Immediate Danger: Current glucose is below 70 mg/dL.'), findsOneWidget);

      // Trigger Active Hyper Guardrail (> 180 mg/dL even if ML says Normal)
      mockInference.nextProbs = [0.95, 0.02, 0.03];
      mockRepo.emitTick(220.0);
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();

      expect(find.text('ACTIVE HYPER'), findsOneWidget);
      expect(find.text('Hyperglycemia Active: Current glucose is above 180 mg/dL.'), findsOneWidget);
    });

    testWidgets('6. Step Now Action Increments Telemetry Buffer Live', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 / 48 Ticks'), findsOneWidget);

      // Tap Step Now button
      await tester.tap(find.byKey(const Key('step_now_button')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(find.text('1 / 48 Ticks'), findsOneWidget);

      // Tap again
      await tester.tap(find.byKey(const Key('step_now_button')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(find.text('2 / 48 Ticks'), findsOneWidget);
    });

    testWidgets('7. Tab 3 Switch to Manual Mode: updates Banner, unlocks full manual form on Tab 2', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Go to Tab 2 (Source)
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pumpAndSettle();

      // Tap Manual 5-Min Input card
      await tester.tap(find.byKey(const Key('source_card_manual')));
      await tester.pumpAndSettle();

      expect(controller.dataSourceMode, equals(DataSourceMode.manualInput));

      // Go to Tab 0 (Monitor): Check Banner
      await tester.tap(find.byKey(const Key('nav_tab_0')));
      await tester.pumpAndSettle();

      expect(find.text('MANUAL 5-MIN INPUT'), findsOneWidget);
      expect(find.text('Step Now'), findsNothing, reason: 'Step Now must be hidden in pure manual mode');

      // Go to Tab 1 (Log): Check full manual form and seed button
      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pumpAndSettle();

      expect(find.text('Full 5-Min Manual Tick Entry'), findsOneWidget);
      expect(find.byKey(const Key('seed_11_ticks_button')), findsOneWidget);
      expect(find.byKey(const Key('push_manual_tick_button')), findsOneWidget);
    });

    testWidgets('8. Tab 3 Switch to Inbuilt Simulator: shows overlay form on Tab 2 and Scenario Lab on Tab 3', (tester) async {
      // Start in manual mode
      await controller.setDataSourceMode(DataSourceMode.manualInput);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Go to Tab 2 (Source)
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pumpAndSettle();

      // Tap Inbuilt Simulator card
      await tester.tap(find.byKey(const Key('source_card_simulator')));
      await tester.pumpAndSettle();

      expect(controller.dataSourceMode, equals(DataSourceMode.inbuiltSimulator));
      expect(find.byKey(const Key('scenario_hypo_button')), findsOneWidget);
      expect(find.byKey(const Key('scenario_hyper_button')), findsOneWidget);

      // Go to Tab 1 (Log): Check overlay form
      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pumpAndSettle();

      expect(find.text('Log Carbs & Insulin Overlay'), findsOneWidget);
      expect(find.byKey(const Key('queue_intake_button')), findsOneWidget);
    });

    testWidgets('9. Switch to Device API: shows honest SENSOR DISCONNECTED state on Monitor tab', (tester) async {
      await controller.setDataSourceMode(DataSourceMode.deviceApi);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Monitor tab must show honest disconnected state
      expect(find.text('SENSOR DISCONNECTED'), findsOneWidget);
      expect(find.text('No physical CGM transmitter connected via BLE or Health Connect.'), findsOneWidget);
      expect(find.text('NO CGM SENSOR CONNECTED'), findsOneWidget);
    });
  });
}
