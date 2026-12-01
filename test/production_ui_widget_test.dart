import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:neuro_cgm/inference/inference_engine.dart';
import 'package:neuro_cgm/main.dart';
import 'package:neuro_cgm/state/app_controller.dart';

class WidgetMockEngine implements InferenceEngine {
  List<double> nextProbs = [0.90, 0.05, 0.05];

  @override
  Future<void> init() async {}

  @override
  Future<List<double>> predict(Float32List temporal, Float32List staticFeatures) async => nextProbs;

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  group('Production Patient UI & Responsive Widget Tests', () {
    late AppController controller;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      controller = AppController(
        inferenceEngine: WidgetMockEngine(),
        enableTimers: false,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    Future<void> pumpAtViewport(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(NeuroCgmApp(controller: controller));
      await tester.pumpAndSettle();
    }

    testWidgets('1. First launch displays Setup Flow with all 3 clean paths and zero overflow (360x780 & 412x915)', (tester) async {
      bool overflowDetected = false;
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('A RenderFlex overflowed')) {
          overflowDetected = true;
        }
        origOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origOnError);

      for (final size in [const Size(360, 780), const Size(412, 915)]) {
        await pumpAtViewport(tester, size);
        expect(find.byType(AppBar), findsNothing);
        expect(find.text('Connect CGM Sensor (API)'), findsOneWidget);
        expect(find.text('Local Virtual CGM Device'), findsOneWidget);
        expect(find.text('Manual 5-Minute Tracking'), findsOneWidget);
        expect(overflowDetected, isFalse);
      }
    });

    testWidgets('2. Manual setup opens clean Monitor with inline Check-In, zero developer leaks, zero sliders', (tester) async {
      bool overflowDetected = false;
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('A RenderFlex overflowed')) {
          overflowDetected = true;
        }
        origOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origOnError);

      await pumpAtViewport(tester, const Size(360, 780));

      await tester.tap(find.byKey(const Key('setup_card_manual')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('start_manual_button')));
      await tester.pumpAndSettle();

      // Verify clean Monitor workspace with Manual Check-In only
      expect(find.byKey(const Key('manual_cgm_field')), findsOneWidget);
      expect(find.byKey(const Key('log_reading_button')), findsOneWidget);
      expect(find.byKey(const Key('pace_fast_button')), findsNothing);
      expect(find.byKey(const Key('open_meal_insulin_sheet')), findsNothing);
      expect(find.byType(Slider), findsNothing);

      // Zero developer leaks in visible tree
      expect(find.textContaining('ONNX'), findsNothing);
      expect(find.textContaining('Seed 11'), findsNothing);
      expect(find.textContaining('ISF'), findsNothing);
      expect(overflowDetected, isFalse);
    });

    testWidgets('3. Manual Log Reading updates Monitor glucose and appends History entry', (tester) async {
      await pumpAtViewport(tester, const Size(412, 915));

      await tester.tap(find.byKey(const Key('setup_card_manual')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('start_manual_button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('manual_cgm_field')), '155');
      await tester.tap(find.byKey(const Key('log_reading_button')));
      await tester.pumpAndSettle();

      expect(find.text('155'), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab_history')));
      await tester.pumpAndSettle();
      expect(find.text('155 mg/dL'), findsOneWidget);
      expect(find.text('In Range'), findsOneWidget);
    });

    testWidgets('4. Local Virtual CGM hides manual glucose box, shows Fast-Forward (5 sec) & sets countdown to 00:05', (tester) async {
      bool overflowDetected = false;
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('A RenderFlex overflowed')) {
          overflowDetected = true;
        }
        origOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origOnError);

      await pumpAtViewport(tester, const Size(360, 780));

      await tester.runAsync(() async {
        await controller.startVirtualCgmDevice(useSixtyDayHistory: false, port: 0);
      });
      await tester.pumpAndSettle();

      // Mode isolation assertions
      expect(find.byKey(const Key('manual_cgm_field')), findsNothing);
      expect(find.byKey(const Key('pace_live_button')), findsOneWidget);
      expect(find.byKey(const Key('pace_fast_button')), findsOneWidget);
      expect(find.byKey(const Key('open_meal_insulin_sheet')), findsOneWidget);

      // Tap Fast-Forward (5 sec)
      await tester.runAsync(() async {
        await controller.setVirtualPace(5);
      });
      await tester.pumpAndSettle();

      expect(find.text('00:05'), findsOneWidget);
      expect(overflowDetected, isFalse);

      await tester.runAsync(() async {
        await controller.switchSourceAndRecalibrate();
      });
    });

    testWidgets('5. Settings has zero sliders/ISF controls; 5-tap Version 1.0.0 opens Developer Diagnostics', (tester) async {
      await pumpAtViewport(tester, const Size(412, 915));

      await tester.runAsync(() async {
        await controller.startManualTracking(initialCgm: 110.0);
      });
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings_button')));
      await tester.pumpAndSettle();

      expect(find.byType(Slider), findsNothing);
      expect(find.textContaining('ISF'), findsNothing);
      expect(find.text('Version 1.0.0'), findsOneWidget);

      final versionFinder = find.byKey(const Key('app_version_tile'));
      for (int i = 0; i < 5; i++) {
        await tester.tap(versionFinder);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();

      expect(find.text('Developer Diagnostics (Read-Only)'), findsOneWidget);
      expect(find.text('ONNX & DSP STATE'), findsOneWidget);
    });
  });
}
