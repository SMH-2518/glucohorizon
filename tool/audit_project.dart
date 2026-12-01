import 'dart:io';

/// Automated Architecture, Zero-Developer-Leak & Production-Polish Compliance Auditor.
/// Exits with code 1 on ANY violation.
void main() {
  stdout.writeln('===============================================================');
  stdout.writeln('      NEURO-CGM PRODUCTION COMPLIANCE & ARCHITECTURE AUDITOR   ');
  stdout.writeln('===============================================================');

  final root = Directory.current;
  int violations = 0;

  void pass(String msg) => stdout.writeln('  [PASS] $msg');
  void fail(String check, String reason) {
    stderr.writeln('  [FAIL] $check: $reason');
    violations++;
  }

  // 1. Model & Android Config Integrity
  stdout.writeln('\n--- 1. MODEL & ANDROID SECURITY INTEGRITY ---');
  final onnxFile = File('${root.path}/assets/cgm_model.onnx');
  if (!onnxFile.existsSync() || onnxFile.lengthSync() <= 10240) {
    fail('ONNX Asset', 'assets/cgm_model.onnx must exist and exceed 10 KB');
  } else {
    pass('assets/cgm_model.onnx verified (${onnxFile.lengthSync()} bytes)');
  }

  final proguardFile = File('${root.path}/android/app/proguard-rules.pro');
  if (!proguardFile.existsSync() ||
      !proguardFile.readAsStringSync().contains('-keep class ai.onnxruntime.** { *; }')) {
    fail('ProGuard Rule', 'Missing "-keep class ai.onnxruntime.** { *; }" in android/app/proguard-rules.pro');
  } else {
    pass('ProGuard keep rule for ai.onnxruntime.** verified');
  }

  final gradleKts = File('${root.path}/android/app/build.gradle.kts');
  final gradleGroovy = File('${root.path}/android/app/build.gradle');
  final gradleFile = gradleKts.existsSync() ? gradleKts : gradleGroovy;
  if (!gradleFile.existsSync()) {
    fail('Gradle Config', 'android/app/build.gradle(.kts) missing');
  } else {
    final gText = gradleFile.readAsStringSync();
    final minSdkMatch = RegExp(r'minSdk\s*=?\s*(\d+)').firstMatch(gText);
    final int? minSdk = minSdkMatch != null ? int.tryParse(minSdkMatch.group(1)!) : null;
    if (minSdk == null || minSdk < 24) {
      fail('Android minSdk', 'minSdk must be explicitly >= 24 (found: $minSdk)');
    } else {
      pass('Android minSdk = $minSdk (>= 24)');
    }
    if (!gText.contains('proguard-rules.pro')) {
      fail('Gradle ProGuard', 'build.gradle must reference proguard-rules.pro');
    } else {
      pass('Release build references proguard-rules.pro');
    }
  }

  final netSecFile = File('${root.path}/android/app/src/main/res/xml/network_security_config.xml');
  if (!netSecFile.existsSync()) {
    fail('Network Security Config', 'Missing network_security_config.xml');
  } else {
    final netXml = netSecFile.readAsStringSync();
    if (!netXml.contains('cleartextTrafficPermitted="false"') ||
        !netXml.contains('127.0.0.1') ||
        !netXml.contains('localhost')) {
      fail('Network Security Config', 'Must block global cleartext and allow only 127.0.0.1 / localhost');
    } else {
      pass('network_security_config.xml enforces HTTPS globally + loopback cleartext');
    }
  }

  final manifestFile = File('${root.path}/android/app/src/main/AndroidManifest.xml');
  if (!manifestFile.existsSync()) {
    fail('AndroidManifest', 'AndroidManifest.xml missing');
  } else {
    final mText = manifestFile.readAsStringSync();
    if (!mText.contains('android.permission.INTERNET') ||
        !mText.contains('@xml/network_security_config')) {
      fail('AndroidManifest', 'Must declare INTERNET permission and @xml/network_security_config');
    } else {
      pass('AndroidManifest wired with INTERNET permission & networkSecurityConfig');
    }
  }

  // 2. True API Decoupling Proof
  stdout.writeln('\n--- 2. TRUE API DECOUPLING & VIRTUAL SERVER PROOF ---');
  final apiClientFile = File('${root.path}/lib/repositories/http_cgm_api_client.dart');
  if (!apiClientFile.existsSync()) {
    fail('API Client', 'Missing lib/repositories/http_cgm_api_client.dart');
  } else {
    final clientText = apiClientFile.readAsStringSync();
    if (clientText.contains('VirtualCgmServer') || clientText.contains('virtual_cgm_server.dart')) {
      fail('Decoupling Violation', 'HttpCgmApiClient MUST NOT import or reference VirtualCgmServer');
    } else {
      pass('HttpCgmApiClient strictly decoupled from VirtualCgmServer');
    }
  }

  final serverFile = File('${root.path}/lib/virtual_device/virtual_cgm_server.dart');
  if (!serverFile.existsSync()) {
    fail('Virtual Server', 'Missing lib/virtual_device/virtual_cgm_server.dart');
  } else {
    final serverText = serverFile.readAsStringSync();
    if (!serverText.contains('InternetAddress.loopbackIPv4') ||
        !serverText.contains('x-api-key') ||
        !serverText.contains('HttpStatus.unauthorized') ||
        !serverText.contains('preloadedDays = 60')) {
      fail('Virtual Server', 'VirtualCgmServer must bind loopbackIPv4, enforce X-API-Key 401, and preload 60 days');
    } else {
      pass('VirtualCgmServer loopback IPv4, X-API-Key 401 auth & 60-day preload verified');
    }
  }

  // 3. Zero Developer Leaks in Patient UI
  stdout.writeln('\n--- 3. ZERO DEVELOPER LEAKS IN PATIENT UI ---');
  final uiDir = Directory('${root.path}/lib/ui');
  final forbiddenUiTerms = [
    'ONNX',
    'Seed 11',
    'Ticks',
    'Scenario Lab',
    '0000181F',
    '0000FEBC',
    'Push 5-Min Tick',
    'Learned_ISF',
    'ISF',
    'Slider(',
  ];

  if (!uiDir.existsSync()) {
    fail('UI Directory', 'lib/ui directory missing');
  } else {
    int uiFilesScanned = 0;
    for (final entity in uiDir.listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        final normalizedPath = entity.path.replaceAll('\\', '/');
        if (normalizedPath.endsWith('/dev_diagnostics_sheet.dart')) {
          continue; // Explicitly exempted hidden modal
        }
        uiFilesScanned++;
        final text = entity.readAsStringSync();
        for (final term in forbiddenUiTerms) {
          if (text.contains(term)) {
            fail('Patient UI Leak', 'Forbidden term "$term" found in $normalizedPath');
          }
        }
      }
    }
    pass('Scanned $uiFilesScanned patient UI files: zero developer leaks found');
  }

  // 4. Zero Shortcuts Scan Across lib/**/*.dart
  stdout.writeln('\n--- 4. ZERO SHORTCUTS & MEMORY SAFETY SCAN ---');
  final libDir = Directory('${root.path}/lib');
  final forbiddenCodeTerms = ['TODO', 'FIXME', 'UnimplementedError', 'argmax'];

  if (libDir.existsSync()) {
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        final text = entity.readAsStringSync();
        for (final term in forbiddenCodeTerms) {
          if (text.contains(term)) {
            fail('Forbidden Pattern', '"$term" found in ${entity.path}');
          }
        }
      }
    }

    final engineFile = File('${root.path}/lib/inference/onnx_inference_engine.dart');
    if (!engineFile.existsSync() || !engineFile.readAsStringSync().contains('.dispose()')) {
      fail('Memory Leak Guard', 'onnx_inference_engine.dart must explicitly call .dispose() on OrtValues');
    } else {
      pass('Zero TODO/FIXME/UnimplementedError/argmax & OrtValue .dispose() verified');
    }
  }

  stdout.writeln('\n===============================================================');
  if (violations == 0) {
    stdout.writeln('  >>> AUDIT RESULT: PASSED (0 VIOLATIONS) <<<');
    stdout.writeln('===============================================================');
    exit(0);
  } else {
    stderr.writeln('  >>> AUDIT RESULT: FAILED ($violations VIOLATIONS) <<<');
    stdout.writeln('===============================================================');
    exit(1);
  }
}
