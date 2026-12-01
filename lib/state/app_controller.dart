import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../calibration/baseline_calibrator.dart';
import '../dsp/signal_processor.dart';
import '../inference/inference_engine.dart';
import '../inference/onnx_inference_engine.dart';
import '../models/cgm_tick.dart';
import '../models/forecast_state.dart';
import '../models/patient_baseline.dart';
import '../repositories/http_cgm_api_client.dart';
import '../virtual_device/virtual_cgm_server.dart';

/// Isolated patient tracking modes. Only the selected mode exists in the active workspace.
enum TrackingMode {
  apiExternal,
  apiVirtualDevice,
  manual,
}

extension TrackingModeX on TrackingMode {
  String get label {
    switch (this) {
      case TrackingMode.apiExternal:
        return 'Live CGM API';
      case TrackingMode.apiVirtualDevice:
        return 'Virtual CGM • Connected';
      case TrackingMode.manual:
        return 'Manual Tracking';
    }
  }
}

/// Central reactive application state coordinating ingestion, DSP, ONNX inference,
/// two-layer clinical safety classification, and countdown polling.
class AppController extends ChangeNotifier {
  static const String _prefSetupComplete = 'neurocgm_setup_complete';
  static const String _prefMode = 'neurocgm_tracking_mode';
  static const String _prefBaseUrl = 'neurocgm_api_base_url';
  static const String _prefApiKey = 'neurocgm_api_key';
  static const String _prefBaseline = 'neurocgm_patient_baseline';

  final SignalProcessor _signalProcessor;
  final InferenceEngine _inferenceEngine;
  final HttpCgmApiClient _apiClient;
  final bool enableTimers;

  VirtualCgmServer? _virtualServer;
  Timer? _countdownTimer;

  bool _isSetupComplete = false;
  bool _isBusy = false;
  bool _isDisposed = false;
  TrackingMode _mode = TrackingMode.manual;
  PatientBaseline _baseline = BaselineCalibrator.buildGeneralBaseline();

  String _baseUrl = '';
  String _apiKey = '';
  int _paceSeconds = 300;
  int _secondsUntilNext = 300;

  String? _setupProgressMessage;
  String? _lastErrorMessage;
  int? _lastHttpStatusCode;
  int? _lastHttpLatencyMs;

  ForecastResult _latestForecast = ForecastResult.initial();
  final List<HistoryEntry> _historyLog = <HistoryEntry>[];

  AppController({
    SignalProcessor? signalProcessor,
    InferenceEngine? inferenceEngine,
    HttpCgmApiClient? apiClient,
    this.enableTimers = true,
  })  : _signalProcessor = signalProcessor ?? SignalProcessor(),
        _inferenceEngine = inferenceEngine ?? OnnxInferenceEngine(),
        _apiClient = apiClient ?? HttpCgmApiClient() {
    _bootstrap();
  }

  // Getters
  bool get isSetupComplete => _isSetupComplete;
  bool get isBusy => _isBusy;
  TrackingMode get mode => _mode;
  PatientBaseline get baseline => _baseline;
  ForecastResult get latestForecast => _latestForecast;
  List<CGMTick> get recentReadings => _signalProcessor.currentBuffer;
  List<HistoryEntry> get historyEntries => List<HistoryEntry>.unmodifiable(_historyLog);
  int get bufferCount => _signalProcessor.bufferCount;
  String get baseUrl => _baseUrl;
  String get apiKey => _apiKey;
  int get paceSeconds => _paceSeconds;
  int get secondsUntilNext => _secondsUntilNext;
  String? get setupProgressMessage => _setupProgressMessage;
  String? get lastErrorMessage => _lastErrorMessage;
  int? get lastHttpStatusCode => _lastHttpStatusCode;
  int? get lastHttpLatencyMs => _lastHttpLatencyMs;
  bool get isVirtualServerRunning => _virtualServer?.isRunning ?? false;

  String get maskedApiKey {
    if (_apiKey.isEmpty) return 'None';
    if (_apiKey.length <= 10) return '••••••••';
    return '${_apiKey.substring(0, 6)}••••••••${_apiKey.substring(_apiKey.length - 4)}';
  }

  String get countdownMmSs {
    final mins = _secondsUntilNext ~/ 60;
    final secs = _secondsUntilNext % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _bootstrap() async {
    try {
      await _inferenceEngine.init();
      final prefs = await SharedPreferences.getInstance();
      final setupDone = prefs.getBool(_prefSetupComplete) ?? false;
      if (!setupDone) return;

      final modeIdx = prefs.getInt(_prefMode);
      final baselineRaw = prefs.getString(_prefBaseline);
      if (modeIdx == null || modeIdx < 0 || modeIdx >= TrackingMode.values.length) {
        return;
      }

      _mode = TrackingMode.values[modeIdx];
      if (baselineRaw != null) {
        _baseline = PatientBaseline.fromJson(jsonDecode(baselineRaw) as Map<String, dynamic>);
      }

      if (_mode == TrackingMode.manual) {
        await startManualTracking(
          initialCgm: 110.0,
          age: _baseline.age,
          bmi: _baseline.bmi,
        );
      } else if (_mode == TrackingMode.apiExternal) {
        final url = prefs.getString(_prefBaseUrl) ?? '';
        final key = prefs.getString(_prefApiKey) ?? '';
        if (url.isNotEmpty && key.isNotEmpty) {
          await connectExternalApi(
            baseUrl: url,
            apiKey: key,
            age: _baseline.age,
            bmi: _baseline.bmi,
          );
        }
      } else if (_mode == TrackingMode.apiVirtualDevice) {
        await startVirtualCgmDevice(
          useSixtyDayHistory: _baseline.historyDaysSynced > 0,
          age: _baseline.age,
          bmi: _baseline.bmi,
        );
      }
    } catch (_) {
      // Fall back cleanly to setup screen on cold start errors
    }
  }

  /// Connects to an external CGM REST server, fetches 60-day history, and computes
  /// the locked personal baseline before transitioning to Monitor.
  Future<void> connectExternalApi({
    required String baseUrl,
    required String apiKey,
    double age = 30.0,
    double bmi = 23.0,
  }) async {
    await _teardownActiveSession();
    _setBusy(true, progress: 'Authenticating...');
    _lastErrorMessage = null;

    try {
      await _inferenceEngine.init();

      final sw = Stopwatch()..start();
      await _apiClient.verifyConnection(baseUrl: baseUrl, apiKey: apiKey);
      _lastHttpStatusCode = 200;

      _setBusy(true, progress: 'Downloading 2-month history...');
      final history = await _apiClient.fetchHistory(baseUrl: baseUrl, apiKey: apiKey, days: 60);
      sw.stop();
      _lastHttpLatencyMs = sw.elapsedMilliseconds;

      _setBusy(true, progress: 'Calibrating personal baseline...');
      final calibrated = await BaselineCalibrator.calibrateFromHistory(
        history,
        _inferenceEngine,
        age: age,
        bmi: bmi,
      );

      _mode = TrackingMode.apiExternal;
      _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      _apiKey = apiKey.trim();
      _paceSeconds = 300;
      _baseline = calibrated;

      await _hydrateWindowAndPredict(history);
      _isSetupComplete = true;
      await _persistState();
      _startPollingTimer();
    } on CgmApiException catch (e) {
      _lastHttpStatusCode = e.statusCode;
      _lastErrorMessage = e.message;
      rethrow;
    } finally {
      _setBusy(false, progress: null);
    }
  }

  /// Starts the isolated loopback HTTP Virtual CGM device on `127.0.0.1`,
  /// authenticates over REST, syncs 60-day history (or general baseline), and begins monitoring.
  Future<void> startVirtualCgmDevice({
    bool useSixtyDayHistory = true,
    double age = 30.0,
    double bmi = 23.0,
    int port = 8787,
  }) async {
    await _teardownActiveSession();
    _setBusy(true, progress: 'Starting local virtual CGM server...');
    _lastErrorMessage = null;

    try {
      await _inferenceEngine.init();
      final server = VirtualCgmServer();
      await server.start(port: port);
      _virtualServer = server;

      final url = server.baseUrl;
      final key = server.apiKey;

      _setBusy(true, progress: 'Authenticating over loopback HTTP...');
      final sw = Stopwatch()..start();
      await _apiClient.verifyConnection(baseUrl: url, apiKey: key);
      _lastHttpStatusCode = 200;

      _setBusy(true, progress: useSixtyDayHistory ? 'Downloading 2-month history...' : 'Syncing recent readings...');
      final history = await _apiClient.fetchHistory(
        baseUrl: url,
        apiKey: key,
        days: useSixtyDayHistory ? 60 : 1,
      );
      sw.stop();
      _lastHttpLatencyMs = sw.elapsedMilliseconds;

      PatientBaseline resolvedBaseline;
      if (useSixtyDayHistory) {
        _setBusy(true, progress: 'Calibrating personal baseline...');
        resolvedBaseline = await BaselineCalibrator.calibrateFromHistory(
          history,
          _inferenceEngine,
          age: age,
          bmi: bmi,
        );
      } else {
        resolvedBaseline = BaselineCalibrator.buildGeneralBaseline(age: age, bmi: bmi);
      }

      _mode = TrackingMode.apiVirtualDevice;
      _baseUrl = url;
      _apiKey = key;
      _paceSeconds = 300;
      _baseline = resolvedBaseline;

      await _hydrateWindowAndPredict(history);
      _isSetupComplete = true;
      await _persistState();
      _startPollingTimer();
    } catch (e) {
      await _virtualServer?.stop();
      _virtualServer = null;
      _lastErrorMessage = e.toString();
      rethrow;
    } finally {
      _setBusy(false, progress: null);
    }
  }

  /// Configures pure Manual 5-Minute Tracking mode with locked General Patient Baseline,
  /// silently priming the 11-point FIR window while stopping all HTTP timers and virtual servers.
  Future<void> startManualTracking({
    double initialCgm = 110.0,
    double age = 30.0,
    double bmi = 23.0,
    double dailyBasalPerHr = 1.0,
  }) async {
    await _teardownActiveSession();
    _setBusy(true, progress: 'Applying general patient baseline...');
    _lastErrorMessage = null;

    try {
      await _inferenceEngine.init();
      _mode = TrackingMode.manual;
      _baseUrl = '';
      _apiKey = '';
      _paceSeconds = 300;
      _baseline = BaselineCalibrator.buildGeneralBaseline(
        age: age,
        bmi: bmi,
        dailyBasalPerHr: dailyBasalPerHr,
      );

      final primer = BaselineCalibrator.buildNeutralPrimerTicks(
        initialCgm,
        basalRate: dailyBasalPerHr,
      );
      final frame = _signalProcessor.seedWindow(primer, baseline: _baseline);
      await _evaluateAndCommitFrame(frame, appendHistoryTick: null);

      _isSetupComplete = true;
      await _persistState();
      _startManualReminderTimer();
    } finally {
      _setBusy(false, progress: null);
    }
  }

  /// Logs a new manual 5-minute reading and runs on-device forecasting immediately.
  Future<void> submitManualReading({
    required double cgm,
    double carbs = 0.0,
    double insulin = 0.0,
  }) async {
    if (_mode != TrackingMode.manual) {
      throw StateError('Manual entry is only enabled in Manual Tracking mode');
    }
    if (cgm < 40.0 || cgm > 400.0) {
      throw ArgumentError('Glucose must be between 40 and 400 mg/dL');
    }
    if (carbs < 0.0 || carbs > 300.0) {
      throw ArgumentError('Carbohydrates must be between 0 and 300 grams');
    }
    if (insulin < 0.0 || insulin > 30.0) {
      throw ArgumentError('Insulin must be between 0 and 30 units');
    }

    final tick = CGMTick(
      timestamp: DateTime.now(),
      cgm: cgm,
      bolus: insulin,
      carbs: carbs,
      basal: 1.0,
    );

    final frame = _signalProcessor.processTick(tick, baseline: _baseline);
    await _evaluateAndCommitFrame(frame, appendHistoryTick: tick);
    _secondsUntilNext = 300;
    notifyListeners();
  }

  /// Logs a meal or insulin bolus to the connected CGM API (`POST /v1/events`).
  Future<void> logMealOrInsulin({
    required double carbs,
    required double bolus,
  }) async {
    if (_mode == TrackingMode.manual) {
      throw StateError('Use submitManualReading in Manual mode');
    }
    if (carbs < 0.0 || carbs > 300.0) {
      throw ArgumentError('Carbohydrates must be between 0 and 300 grams');
    }
    if (bolus < 0.0 || bolus > 30.0) {
      throw ArgumentError('Insulin must be between 0 and 30 units');
    }

    await _apiClient.postEvent(
      baseUrl: _baseUrl,
      apiKey: _apiKey,
      carbs: carbs,
      bolus: bolus,
    );
  }

  /// Switches the Local Virtual CGM device between Live (`300s`) and Fast-Forward (`5s`) pace.
  Future<void> setVirtualPace(int paceSeconds) async {
    if (_mode != TrackingMode.apiVirtualDevice) return;
    final int targetPace = (paceSeconds == 5) ? 5 : 300;

    await _apiClient.postControl(
      baseUrl: _baseUrl,
      apiKey: _apiKey,
      payload: {'action': 'set_pace', 'pace_seconds': targetPace},
    );

    _paceSeconds = targetPace;
    _secondsUntilNext = targetPace;
    _startPollingTimer();
    notifyListeners();
  }

  /// Advances the Virtual CGM clock by +5 simulated minutes immediately over HTTP.
  Future<void> stepVirtualDeviceNow() async {
    if (_mode != TrackingMode.apiVirtualDevice) return;
    await _apiClient.postControl(
      baseUrl: _baseUrl,
      apiKey: _apiKey,
      payload: {'action': 'step'},
    );
    await refreshFromApi();
    _secondsUntilNext = _paceSeconds;
    notifyListeners();
  }

  /// Dispatches diagnostic scenario triggers over HTTP when running the Virtual CGM device.
  Future<void> triggerVirtualScenario(String action) async {
    if (_mode != TrackingMode.apiVirtualDevice) return;
    await _apiClient.postControl(
      baseUrl: _baseUrl,
      apiKey: _apiKey,
      payload: {'action': action},
    );
  }

  /// Polls `GET /v1/latest` over HTTP and updates forecast state honestly.
  Future<void> refreshFromApi() async {
    if (_mode == TrackingMode.manual || _baseUrl.isEmpty) return;

    final sw = Stopwatch()..start();
    try {
      final tick = await _apiClient.fetchLatest(baseUrl: _baseUrl, apiKey: _apiKey);
      sw.stop();
      _lastHttpStatusCode = 200;
      _lastHttpLatencyMs = sw.elapsedMilliseconds;
      _lastErrorMessage = null;

      final existingLast = _signalProcessor.currentBuffer.isNotEmpty
          ? _signalProcessor.currentBuffer.last
          : null;

      // Avoid duplicating identical timestamps if polled prematurely
      if (existingLast != null && tick.timestamp == existingLast.timestamp) {
        notifyListeners();
        return;
      }

      final frame = _signalProcessor.processTick(tick, baseline: _baseline);
      await _evaluateAndCommitFrame(frame, appendHistoryTick: tick);
    } on CgmApiException catch (e) {
      sw.stop();
      _lastHttpStatusCode = e.statusCode;
      _lastHttpLatencyMs = sw.elapsedMilliseconds;
      _lastErrorMessage = e.message;
      _latestForecast = ForecastResult.offline(
        message: e.message,
        lastKnown: _latestForecast,
      );
      notifyListeners();
    }
  }

  /// Exits the active session cleanly and returns to onboarding/setup.
  Future<void> switchSourceAndRecalibrate() async {
    await _teardownActiveSession();
    _isSetupComplete = false;
    _baseUrl = '';
    _apiKey = '';
    _lastErrorMessage = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSetupComplete, false);
    } catch (_) {
      // Ignore in test environments without platform prefs
    }
    notifyListeners();
  }

  Future<void> _hydrateWindowAndPredict(List<CGMTick> history) async {
    if (history.isEmpty) {
      _latestForecast = ForecastResult.offline(message: 'No sensor readings available.');
      notifyListeners();
      return;
    }

    final frame = _signalProcessor.seedWindow(history, baseline: _baseline);
    await _evaluateAndCommitFrame(frame, appendHistoryTick: null);

    // Seed trailing 24 history entries cleanly with consistent single-source status
    _historyLog.clear();
    final trailingStart = history.length > 24 ? history.length - 24 : 0;
    for (int i = history.length - 1; i >= trailingStart; i--) {
      final t = history[i];
      final ClinicalStatus rowStatus;
      if (i == history.length - 1) {
        rowStatus = _latestForecast.status;
      } else {
        rowStatus = evaluateClinicalStatus(
          currentCgm: t.cgm,
          probHypo: 0.0,
          probHyper: 0.0,
          baseline: _baseline,
        );
      }
      _historyLog.add(HistoryEntry(tick: t, status: rowStatus));
    }
    notifyListeners();
  }

  Future<void> _evaluateAndCommitFrame(
    ProcessedFrame frame, {
    required CGMTick? appendHistoryTick,
  }) async {
    double pNormal = 1.0;
    double pHypo = 0.0;
    double pHyper = 0.0;

    if (frame.isReady) {
      final probs = await _inferenceEngine.predict(frame.temporalTensor, frame.staticTensor);
      if (_isDisposed) return;
      pNormal = probs[0];
      pHypo = probs[1];
      pHyper = probs[2];
    }

    final status = evaluateClinicalStatus(
      currentCgm: frame.currentCgm,
      probHypo: pHypo,
      probHyper: pHyper,
      baseline: _baseline,
    );

    _latestForecast = ForecastResult(
      status: status,
      currentCgm: frame.currentCgm,
      velocityMgDlPerMin: frame.velocity,
      trendLabel: frame.trendLabel,
      currentIob: frame.currentIob,
      currentCob: frame.currentCob,
      probNormal: pNormal,
      probHypo: pHypo,
      probHyper: pHyper,
      bufferCount: frame.bufferCount,
      timestamp: appendHistoryTick?.timestamp ??
          (frame.timestamps.isNotEmpty ? frame.timestamps.last : DateTime.now()),
    );

    if (appendHistoryTick != null) {
      _historyLog.insert(0, HistoryEntry(tick: appendHistoryTick, status: status));
      while (_historyLog.length > 100) {
        _historyLog.removeLast();
      }
    }

    notifyListeners();
  }

  /// Single Source of Truth Two-Layer Clinical Safety Classification:
  /// Layer 1 (Deterministic Active Override):
  ///   - currentCgm < 70.0  -> lowNow
  ///   - currentCgm > 180.0 -> highNow
  /// Layer 2 (30-Min Neural Forecast — never max-probability selection):
  ///   - probHypo >= baseline.hypoThreshold  -> lowRisk30m (overrides high on tie)
  ///   - probHyper >= baseline.hyperThreshold -> highRisk30m
  ///   - Else -> inRange
  static ClinicalStatus evaluateClinicalStatus({
    required double currentCgm,
    required double probHypo,
    required double probHyper,
    required PatientBaseline baseline,
  }) {
    if (currentCgm < 70.0) {
      return ClinicalStatus.lowNow;
    }
    if (currentCgm > 180.0) {
      return ClinicalStatus.highNow;
    }
    if (probHypo >= baseline.hypoThreshold) {
      return ClinicalStatus.lowRisk30m;
    }
    if (probHyper >= baseline.hyperThreshold) {
      return ClinicalStatus.highRisk30m;
    }
    return ClinicalStatus.inRange;
  }

  void _startPollingTimer() {
    _countdownTimer?.cancel();
    _secondsUntilNext = _paceSeconds;
    if (!enableTimers) return;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isDisposed) return;
      if (_secondsUntilNext > 1) {
        _secondsUntilNext--;
        notifyListeners();
      } else {
        _secondsUntilNext = _paceSeconds;
        refreshFromApi();
      }
    });
  }

  void _startManualReminderTimer() {
    _countdownTimer?.cancel();
    _secondsUntilNext = 300;
    if (!enableTimers) return;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isDisposed) return;
      if (_secondsUntilNext > 0) {
        _secondsUntilNext--;
        notifyListeners();
      }
    });
  }

  Future<void> _teardownActiveSession() async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    await _virtualServer?.stop();
    _virtualServer = null;
    _signalProcessor.clear();
    _historyLog.clear();
  }

  void _setBusy(bool busy, {String? progress}) {
    _isBusy = busy;
    _setupProgressMessage = progress;
    notifyListeners();
  }

  Future<void> _persistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSetupComplete, _isSetupComplete);
      await prefs.setInt(_prefMode, _mode.index);
      await prefs.setString(_prefBaseUrl, _baseUrl);
      await prefs.setString(_prefApiKey, _apiKey);
      await prefs.setString(_prefBaseline, jsonEncode(_baseline.toJson()));
    } catch (_) {
      // Ignore persistence failures in headless widget tests
    }
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _countdownTimer?.cancel();
    _virtualServer?.stop();
    _inferenceEngine.dispose();
    super.dispose();
  }
}
