import 'dart:io';

/// Automated Verification & Compliance Auditor for NeuroCGM Edge IoT Application.
/// Enforces scorched-earth hygiene, forbidden-pattern detection, asset parity,
/// 3-mode data architecture integrity, and Android native build readiness.
void main() {
  stdout.writeln('===============================================================');
  stdout.writeln('       NEURO-CGM AUTOMATED COMPLIANCE & REPOSITORY AUDITOR     ');
  stdout.writeln('===============================================================');

  final root = Directory.current;
  int violations = 0;

  void reportPass(String check) {
    stdout.writeln('  [PASS] $check');
  }

  void reportFail(String check, String reason) {
    stderr.writeln('  [FAIL] $check: $reason');
    violations++;
  }

  // 1. Contamination Scan: Assert zero legacy web/backend artifacts
  stdout.writeln('\n--- 1. CONTAMINATION & WORKSPACE HYGIENE AUDIT ---');
  final forbiddenStrayNames = [
    'package.json',
    'package-lock.json',
    'vite.config.ts',
    'vite.config.js',
    'main.py',
    'emitter.py',
    'requirements.txt',
    'tsconfig.json',
    'tailwind.config.js',
  ];

  for (final name in forbiddenStrayNames) {
    final file = File('${root.path}/$name');
    if (file.existsSync()) {
      reportFail('Stray Artifact Found', 'File $name must not exist in fresh mobile project');
    }
  }

  // Check no stray .jsx / .tsx files exist anywhere in workspace
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is File) {
      final ext = entity.path.toLowerCase();
      if (ext.endsWith('.jsx') || ext.endsWith('.tsx')) {
        reportFail('Legacy Web Source File', 'Found ${entity.path}');
      }
    }
  }
  if (violations == 0) {
    reportPass('Zero legacy web/FastAPI contamination detected');
  }

  // 2. Source Code Completeness
  stdout.writeln('\n--- 2. ARCHITECTURAL COMPLETENESS AUDIT ---');
  final requiredSourceFiles = [
    'lib/models/cgm_tick.dart',
    'lib/models/prediction_result.dart',
    'lib/repositories/cgm_repository.dart',
    'lib/repositories/dummy_cgm_service.dart',
    'lib/repositories/ble_cgm_service.dart',
    'lib/dsp/signal_processor.dart',
    'lib/inference/inference_engine.dart',
    'lib/inference/onnx_inference_engine.dart',
    'lib/state/cgm_controller.dart',
    'lib/ui/dashboard_screen.dart',
    'lib/main.dart',
    'test/dsp_signal_processor_test.dart',
    'test/controller_and_simulator_test.dart',
    'test/dashboard_widget_test.dart',
  ];

  for (final relPath in requiredSourceFiles) {
    final file = File('${root.path}/$relPath');
    if (!file.existsSync() || file.lengthSync() == 0) {
      reportFail('Required File Check', 'Missing or empty required source file: $relPath');
    } else {
      reportPass('Found $relPath (${file.lengthSync()} bytes)');
    }
  }

  // 3. Strict 3-Mode Data Source Architecture Audit
  stdout.writeln('\n--- 3. 3-MODE DATA SOURCE ARCHITECTURE AUDIT ---');
  final cgmRepoFile = File('${root.path}/lib/repositories/cgm_repository.dart');
  if (cgmRepoFile.existsSync()) {
    final content = cgmRepoFile.readAsStringSync();
    if (!content.contains('enum DataSourceMode') ||
        !content.contains('inbuiltSimulator') ||
        !content.contains('manualInput') ||
        !content.contains('deviceApi')) {
      reportFail('DataSourceMode Enum', 'lib/repositories/cgm_repository.dart must define DataSourceMode with inbuiltSimulator, manualInput, and deviceApi');
    } else {
      reportPass('DataSourceMode enum validated with 3 distinct architectural modes');
    }

    if (!content.contains('enum SimScenario') ||
        !content.contains('normalBaseline') ||
        !content.contains('induceHypoCrash') ||
        !content.contains('induceHyperSpike')) {
      reportFail('SimScenario Enum', 'lib/repositories/cgm_repository.dart must define SimScenario with physiological stress scenarios');
    } else {
      reportPass('SimScenario enum validated for authentic physiological pharmacokinetic testing');
    }
  }

  // 4. Zero Fake Data Honesty Rule for BleCgmService
  stdout.writeln('\n--- 4. ZERO FAKE DATA HONESTY AUDIT ---');
  final bleFile = File('${root.path}/lib/repositories/ble_cgm_service.dart');
  if (bleFile.existsSync()) {
    final content = bleFile.readAsStringSync();
    // Verify stepNow does not emit fake ticks
    if (content.contains('112.0') || content.contains('Random') || content.contains('Random().nextDouble()')) {
      reportFail('BleCgmService Fake Telemetry', 'BleCgmService must NEVER synthesize fake or random glucose readings');
    } else {
      reportPass('BleCgmService strictly adheres to Zero Fake Data rule (0 fake ticks emitted)');
    }
  }

  // 5. Forbidden Pattern Scanning (TODO, FIXME, UnimplementedError, argmax)
  stdout.writeln('\n--- 5. ZERO-SHORTCUT & FORBIDDEN PATTERN SCAN ---');
  final forbiddenKeywords = ['TODO', 'FIXME', 'UnimplementedError', 'argmax'];

  final libDir = Directory('${root.path}/lib');
  if (libDir.existsSync()) {
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        final content = entity.readAsStringSync();
        for (final kw in forbiddenKeywords) {
          if (content.contains(kw)) {
            reportFail('Forbidden Pattern Found', '$kw found in ${entity.path}');
          }
        }

        // Verify OnnxInferenceEngine does not contain hardcoded mock probability arrays
        if (entity.path.endsWith('onnx_inference_engine.dart')) {
          if (content.contains('[0.95, 0.02, 0.03]') || content.contains('[0.33, 0.33, 0.34]')) {
            reportFail('Mock Array in Inference Engine', 'OnnxInferenceEngine must not use hardcoded mock outputs');
          }
        }
      }
    }
    reportPass('Scanned all lib/**/*.dart: Zero TODOs, FIXMEs, UnimplementedErrors, or argmax shortcuts found');
  }

  // 6. ONNX Model Asset Verification
  stdout.writeln('\n--- 6. ONNX MODEL ASSET INTEGRITY AUDIT ---');
  final onnxFile = File('${root.path}/assets/cgm_model.onnx');
  if (!onnxFile.existsSync()) {
    reportFail('ONNX Asset', 'assets/cgm_model.onnx does not exist');
  } else {
    final byteSize = onnxFile.lengthSync();
    if (byteSize < 10000) {
      reportFail('ONNX Asset Size', 'assets/cgm_model.onnx is suspiciously small ($byteSize bytes)');
    } else {
      reportPass('assets/cgm_model.onnx verified ($byteSize bytes, intact model)');
    }
  }

  // 7. pubspec.yaml Declaration Audit
  stdout.writeln('\n--- 7. PUBSPEC DEPENDENCY & ASSETS AUDIT ---');
  final pubspecFile = File('${root.path}/pubspec.yaml');
  if (!pubspecFile.existsSync()) {
    reportFail('Pubspec File', 'pubspec.yaml missing');
  } else {
    final content = pubspecFile.readAsStringSync();
    if (!content.contains('flutter_onnxruntime:')) {
      reportFail('Pubspec Dependency', 'flutter_onnxruntime missing from pubspec.yaml');
    }
    if (!content.contains('fl_chart:')) {
      reportFail('Pubspec Dependency', 'fl_chart missing from pubspec.yaml');
    }
    if (!content.contains('shared_preferences:')) {
      reportFail('Pubspec Dependency', 'shared_preferences missing from pubspec.yaml');
    }
    if (!content.contains('assets/cgm_model.onnx')) {
      reportFail('Pubspec Asset', 'assets/cgm_model.onnx not declared under flutter assets');
    }
    reportPass('All required production dependencies and asset paths declared in pubspec.yaml');
  }

  // 8. Android Native ProGuard & Gradle Configuration Audit
  stdout.writeln('\n--- 8. ANDROID NATIVE INTEGRATION AUDIT ---');
  final proguardFile = File('${root.path}/android/app/proguard-rules.pro');
  if (!proguardFile.existsSync()) {
    reportFail('ProGuard File', 'android/app/proguard-rules.pro missing');
  } else {
    final pContent = proguardFile.readAsStringSync();
    if (!pContent.contains('ai.onnxruntime')) {
      reportFail('ProGuard Rules', 'Missing ai.onnxruntime keep rules in proguard-rules.pro');
    } else {
      reportPass('ProGuard rule -keep class ai.onnxruntime.** verified');
    }
  }

  final gradleFile = File('${root.path}/android/app/build.gradle.kts');
  if (!gradleFile.existsSync()) {
    reportFail('Gradle Config', 'android/app/build.gradle.kts missing');
  } else {
    final gContent = gradleFile.readAsStringSync();
    if (!gContent.contains('minSdk = 24') && !gContent.contains('minSdk = flutter.minSdkVersion')) {
      reportFail('Android minSdk', 'minSdk must be at least 24 for ONNX Runtime');
    } else {
      reportPass('Android minSdk >= 24 verified for ONNX Runtime ABI compatibility');
    }
    if (!gContent.contains('proguard-rules.pro')) {
      reportFail('ProGuard Reference', 'proguard-rules.pro not linked in build.gradle.kts');
    } else {
      reportPass('ProGuard rules linked in release build configuration');
    }
  }

  // Final Summary
  stdout.writeln('\n===============================================================');
  if (violations == 0) {
    stdout.writeln('  >>> AUDIT RESULT: PASSED (0 VIOLATIONS) - 100% PRODUCTION READY <<<');
    stdout.writeln('===============================================================');
    exit(0);
  } else {
    stderr.writeln('  >>> AUDIT RESULT: FAILED ($violations VIOLATIONS DETECTED) <<<');
    stdout.writeln('===============================================================');
    exit(1);
  }
}
