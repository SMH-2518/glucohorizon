import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cgm_tick.dart';
import '../models/prediction_result.dart';
import '../repositories/cgm_repository.dart';
import '../repositories/dummy_cgm_service.dart';
import '../repositories/ble_cgm_service.dart';
import '../dsp/signal_processor.dart';
import '../inference/inference_engine.dart';
import '../inference/onnx_inference_engine.dart';

/// Central reactive controller orchestrating Repository -> DSP -> Inference -> UI.
class CgmController extends ChangeNotifier {
  static const String prefKeyAge = 'neuro_cgm_patient_age';
  static const String prefKeyBmi = 'neuro_cgm_patient_bmi';
  static const String prefKeyIsf = 'neuro_cgm_patient_isf';
  static const String prefKeyHypoThreshold = 'neuro_cgm_hypo_threshold';
  static const String prefKeyHyperThreshold = 'neuro_cgm_hyper_threshold';
  static const String prefKeyBaselineCgmMean = 'neuro_cgm_baseline_cgm_mean';
  static const String prefKeyBaselineCgmStd = 'neuro_cgm_baseline_cgm_std';
  static const String prefKeyDataSourceMode = 'neuro_cgm_data_source_mode';

  static const double defaultHypoThreshold = 0.55;
  static const double defaultHyperThreshold = 0.55;
  static const double minThreshold = 0.30;
  static const double maxThreshold = 0.90;

  final SignalProcessor _signalProcessor;
  final InferenceEngine _inferenceEngine;
  final bool enableCountdownTimer;

  CGMRepository _repository;
  StreamSubscription<CGMTick>? _tickSub;

  Timer? _countdownTimer;
  int _secondsRemaining = 300;
  PollingMode _pollingMode = PollingMode.edgeBattery;
  DataSourceMode _dataSourceMode = DataSourceMode.inbuiltSimulator;

  // Patient Profile Parameters (persisted via shared_preferences)
  double _age = 22.0;
  double _bmi = 22.0;
  double _calibratedIsf = -0.950;
  double _hypoThreshold = defaultHypoThreshold;
  double _hyperThreshold = defaultHyperThreshold;
  double _baselineCgmMean = SignalProcessor.defaultBaselineCgmMean;
  double _baselineCgmStd = SignalProcessor.defaultBaselineCgmStd;
  final double _baselineIobMean = SignalProcessor.defaultBaselineIobMean;
  final double _baselineIobStd = SignalProcessor.defaultBaselineIobStd;
  final double _baselineCobMean = SignalProcessor.defaultBaselineCobMean;
  final double _baselineCobStd = SignalProcessor.defaultBaselineCobStd;

  // Staged Carbohydrates & Insulin Bolus Queue
  double _pendingCarbs = 0.0;
  double _pendingBolus = 0.0;

  // Manual Ingestion Telemetry Records
  DateTime? _lastManualEntryTime;

  // Single-source-of-truth log history pairing each tick with controller-evaluated status
  final List<TickLogEntry> _logHistory = <TickLogEntry>[];
  final Queue<CGMTick> _incomingTickQueue = Queue<CGMTick>();
  Future<void>? _activeTickDrainFuture;

  // Latest clinical telemetry state
  PredictionResult _latestResult = PredictionResult.initial();
  ProcessedFrame? _latestFrame;
  bool _isDisposed = false;

  CgmController({
    CGMRepository? repository,
    SignalProcessor? signalProcessor,
    InferenceEngine? inferenceEngine,
    DataSourceMode initialMode = DataSourceMode.inbuiltSimulator,
    this.enableCountdownTimer = true,
  })  : _signalProcessor = signalProcessor ?? SignalProcessor(),
        _inferenceEngine = inferenceEngine ?? OnnxInferenceEngine(),
        _repository = repository ?? DummyCgmService(autoStart: enableCountdownTimer),
        _dataSourceMode = initialMode {
    _subscribeToRepository();
    if (_dataSourceMode == DataSourceMode.inbuiltSimulator && enableCountdownTimer) {
      _startCountdown();
    } else if (_dataSourceMode == DataSourceMode.deviceApi) {
      _latestResult = PredictionResult.disconnected();
    }
    _initController();
  }

  // Getters
  PredictionResult get latestResult => _latestResult;
  ProcessedFrame? get latestFrame => _latestFrame;
  PollingMode get pollingMode => _pollingMode;
  DataSourceMode get dataSourceMode => _dataSourceMode;
  bool get isBleActive => _dataSourceMode == DataSourceMode.deviceApi;
  bool get isBleConnected => (_repository is BleCgmService) && (_repository as BleCgmService).isConnected;
  DeviceConnectionState get bleConnectionState {
    if (_repository is BleCgmService) {
      return (_repository as BleCgmService).connectionState;
    }
    return DeviceConnectionState.disconnected;
  }

  int get secondsRemaining => _secondsRemaining;
  double get age => _age;
  double get bmi => _bmi;
  double get calibratedIsf => _calibratedIsf;
  double get hypoThreshold => _hypoThreshold;
  double get hyperThreshold => _hyperThreshold;
  double get baselineCgmMean => _baselineCgmMean;
  double get baselineCgmStd => _baselineCgmStd;
  double get baselineIobMean => _baselineIobMean;
  double get baselineIobStd => _baselineIobStd;
  double get baselineCobMean => _baselineCobMean;
  double get baselineCobStd => _baselineCobStd;
  double get pendingCarbs => _pendingCarbs;
  double get pendingBolus => _pendingBolus;
  DateTime? get lastManualEntryTime => _lastManualEntryTime;
  List<CGMTick> get currentBuffer => _signalProcessor.currentBuffer;
  int get bufferCount => _signalProcessor.bufferCount;

  /// Returns recent ticks from the DSP ring buffer in reverse chronological order (newest first).
  List<CGMTick> get recentTicks {
    final list = _signalProcessor.currentBuffer.reversed.take(8).toList(growable: false);
    return list;
  }

  /// Returns recent log entries pairing each tick with its single-source-of-truth RiskStatus (newest first).
  List<TickLogEntry> get recentLogEntries {
    return _logHistory.reversed.take(8).toList(growable: false);
  }

  String get countdownMmSs {
    final mins = _secondsRemaining ~/ 60;
    final secs = _secondsRemaining % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _initController() async {
    try {
      await _loadPersistedProfile();
      if (_isDisposed) return;
      await _inferenceEngine.init();
    } catch (_) {
      // Ignored in test / headless setups
    }
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  Future<void> _loadPersistedProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _age = prefs.getDouble(prefKeyAge) ?? 22.0;
      _bmi = prefs.getDouble(prefKeyBmi) ?? 22.0;
      _calibratedIsf = prefs.getDouble(prefKeyIsf) ?? -0.950;
      _hypoThreshold = (prefs.getDouble(prefKeyHypoThreshold) ?? defaultHypoThreshold)
          .clamp(minThreshold, maxThreshold);
      _hyperThreshold = (prefs.getDouble(prefKeyHyperThreshold) ?? defaultHyperThreshold)
          .clamp(minThreshold, maxThreshold);
      _baselineCgmMean = prefs.getDouble(prefKeyBaselineCgmMean) ??
          SignalProcessor.defaultBaselineCgmMean;
      _baselineCgmStd = prefs.getDouble(prefKeyBaselineCgmStd) ??
          SignalProcessor.defaultBaselineCgmStd;

      final savedModeIndex = prefs.getInt(prefKeyDataSourceMode);
      if (savedModeIndex != null && savedModeIndex >= 0 && savedModeIndex < DataSourceMode.values.length) {
        final mode = DataSourceMode.values[savedModeIndex];
        if (mode != _dataSourceMode) {
          await setDataSourceMode(mode);
        }
      }
      notifyListeners();
    } catch (_) {
      // Graceful fallback to default values in headless/test environments
    }
  }

  Future<void> updateProfile({
    double? age,
    double? bmi,
    double? calibratedIsf,
    double? hypoThreshold,
    double? hyperThreshold,
    double? baselineCgmMean,
    double? baselineCgmStd,
  }) async {
    if (age != null) _age = age;
    if (bmi != null) _bmi = bmi;
    if (calibratedIsf != null) _calibratedIsf = calibratedIsf;
    if (hypoThreshold != null) {
      _hypoThreshold = hypoThreshold.clamp(minThreshold, maxThreshold);
    }
    if (hyperThreshold != null) {
      _hyperThreshold = hyperThreshold.clamp(minThreshold, maxThreshold);
    }
    if (baselineCgmMean != null && baselineCgmMean >= 40.0 && baselineCgmMean <= 400.0) {
      _baselineCgmMean = baselineCgmMean;
    }
    if (baselineCgmStd != null && baselineCgmStd >= SignalProcessor.minStdCgm) {
      _baselineCgmStd = baselineCgmStd;
    }

    if (hypoThreshold != null || hyperThreshold != null) {
      _reclassifyLatestWithCurrentThresholds();
    }

    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      if (age != null) await prefs.setDouble(prefKeyAge, _age);
      if (bmi != null) await prefs.setDouble(prefKeyBmi, _bmi);
      if (calibratedIsf != null) await prefs.setDouble(prefKeyIsf, _calibratedIsf);
      if (hypoThreshold != null) await prefs.setDouble(prefKeyHypoThreshold, _hypoThreshold);
      if (hyperThreshold != null) await prefs.setDouble(prefKeyHyperThreshold, _hyperThreshold);
      if (baselineCgmMean != null) await prefs.setDouble(prefKeyBaselineCgmMean, _baselineCgmMean);
      if (baselineCgmStd != null) await prefs.setDouble(prefKeyBaselineCgmStd, _baselineCgmStd);
    } catch (_) {
      // Ignored in test mocks
    }
  }

  /// Updates clinical alert probability thresholds (clamped to [0.30, 0.90]) and immediately re-evaluates current status.
  Future<void> updateThresholds({
    required double hypoThreshold,
    required double hyperThreshold,
  }) async {
    await updateProfile(
      hypoThreshold: hypoThreshold,
      hyperThreshold: hyperThreshold,
    );
  }

  void _reclassifyLatestWithCurrentThresholds() {
    if (_latestResult.status == RiskStatus.disconnected || _logHistory.isEmpty) {
      return;
    }
    final newStatus = evaluateClinicalStatus(
      currentCgm: _latestResult.currentCgm,
      bufferCount: _latestResult.bufferCount,
      probNormal: _latestResult.probNormal,
      probHypo: _latestResult.probHypo,
      probHyper: _latestResult.probHyper,
      hypoThreshold: _hypoThreshold,
      hyperThreshold: _hyperThreshold,
    );
    _latestResult = PredictionResult(
      status: newStatus,
      probNormal: _latestResult.probNormal,
      probHypo: _latestResult.probHypo,
      probHyper: _latestResult.probHyper,
      currentCgm: _latestResult.currentCgm,
      velocityMgDlPerMin: _latestResult.velocityMgDlPerMin,
      currentIob: _latestResult.currentIob,
      currentCob: _latestResult.currentCob,
      bufferCount: _latestResult.bufferCount,
    );
    _logHistory[_logHistory.length - 1] = _logHistory.last.copyWith(status: newStatus);
  }

  void _subscribeToRepository() {
    _tickSub?.cancel();
    _tickSub = _repository.tickStream.listen((tick) {
      _handleIncomingTick(tick);
    });
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _resetCountdownSeconds();
    if (!enableCountdownTimer) return;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_secondsRemaining > 0) {
        _secondsRemaining--;
        notifyListeners();
      } else {
        if (_pendingCarbs > 0 || _pendingBolus > 0) {
          _repository.injectCarbs(_pendingCarbs);
          _repository.injectBolus(_pendingBolus);
          _pendingCarbs = 0.0;
          _pendingBolus = 0.0;
        }
        _resetCountdownSeconds();
      }
    });
  }

  void _resetCountdownSeconds() {
    switch (_pollingMode) {
      case PollingMode.edgeBattery:
        _secondsRemaining = 300;
        break;
      case PollingMode.demo5Sec:
        _secondsRemaining = 5;
        break;
    }
    notifyListeners();
  }

  /// Sets telemetry polling mode (edgeBattery 300s vs demo5Sec 5s) for the internal simulator.
  void setPollingMode(PollingMode mode) {
    if (_pollingMode == mode) return;
    _pollingMode = mode;
    _repository.setMode(mode);
    _resetCountdownSeconds();
    notifyListeners();
  }

  /// Refactored Mode-Switch Hygiene Rule:
  /// 1. Cancel active streams and timers from the previous mode immediately.
  /// 2. Clear the 48-tick SignalProcessor ring buffer and pending intake queue.
  /// 3. Reset predictions and persist selected DataSourceMode in SharedPreferences.
  Future<void> setDataSourceMode(DataSourceMode mode) async {
    if (_dataSourceMode == mode) return;

    // 1. Cancel timers and active subscription
    _countdownTimer?.cancel();
    _tickSub?.cancel();
    _repository.dispose();

    // 2. Clear DSP buffer, log history, queue, and staged intakes
    _incomingTickQueue.clear();
    _signalProcessor.clear();
    _logHistory.clear();
    _pendingCarbs = 0.0;
    _pendingBolus = 0.0;
    _latestFrame = null;

    _dataSourceMode = mode;

    // 3. Configure ingestion architecture per mode
    switch (mode) {
      case DataSourceMode.inbuiltSimulator:
        _latestResult = PredictionResult.initial();
        _repository = DummyCgmService(
          initialMode: _pollingMode,
          autoStart: enableCountdownTimer,
        );
        _subscribeToRepository();
        if (enableCountdownTimer) {
          _startCountdown();
        }
        break;

      case DataSourceMode.manualInput:
        // Complete timer isolation: no auto-ticks, no countdown timer
        _secondsRemaining = 0;
        _latestResult = PredictionResult.initial();
        _repository = BleCgmService(); // dormant stub
        break;

      case DataSourceMode.deviceApi:
        // Complete simulator timer isolation
        _secondsRemaining = 0;
        _latestResult = PredictionResult.disconnected();
        _repository = BleCgmService();
        _subscribeToRepository();
        break;
    }

    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefKeyDataSourceMode, mode.index);
    } catch (_) {
      // Ignored in test environments
    }
  }

  /// Backward-compatible bridge for BLE toggle in legacy bottom sheet.
  void toggleBleSource(bool enableBle) {
    setDataSourceMode(enableBle ? DataSourceMode.deviceApi : DataSourceMode.inbuiltSimulator);
  }

  /// Stages carbohydrates (grams) and bolus insulin (units) for the next 5-minute telemetry tick.
  void queueMealAndInsulin({required double carbs, required double bolus}) {
    if (carbs < 0.0 || carbs > 300.0) {
      throw ArgumentError('Carbohydrates must be between 0 and 300 grams (received: $carbs)');
    }
    if (bolus < 0.0 || bolus > 30.0) {
      throw ArgumentError('Bolus insulin must be between 0 and 30 Units (received: $bolus)');
    }

    _pendingCarbs += carbs;
    _pendingBolus += bolus;

    notifyListeners();
  }

  /// Submits an authentic discrete 5-minute telemetry tick in manual input mode.
  Future<void> submitManualTick({
    required double cgm,
    required double carbs,
    required double bolus,
    required double basal,
  }) async {
    if (_dataSourceMode != DataSourceMode.manualInput) {
      throw StateError('submitManualTick is only permitted in DataSourceMode.manualInput');
    }
    if (cgm < 40.0 || cgm > 400.0) {
      throw ArgumentError('CGM glucose must be between 40 and 400 mg/dL (received: $cgm)');
    }
    if (carbs < 0.0 || carbs > 300.0) {
      throw ArgumentError('Carbs must be between 0 and 300 grams (received: $carbs)');
    }
    if (bolus < 0.0 || bolus > 30.0) {
      throw ArgumentError('Bolus must be between 0 and 30 Units (received: $bolus)');
    }
    if (basal < 0.0 || basal > 10.0) {
      throw ArgumentError('Basal must be between 0 and 10 U/hr (received: $basal)');
    }

    final tick = CGMTick(
      timestamp: DateTime.now(),
      cgm: cgm,
      bolus: bolus,
      carbs: carbs,
      basal: basal,
    );

    _lastManualEntryTime = DateTime.now();
    await _handleIncomingTick(tick);
  }

  /// Seeds 11 normal ticks (default 110.0 mg/dL) to fill the Savitzky-Golay FIR window.
  Future<void> seedNormalTicks([double glucose = 110.0]) async {
    if (_dataSourceMode != DataSourceMode.manualInput) {
      throw StateError('seedNormalTicks is only permitted in DataSourceMode.manualInput');
    }

    _signalProcessor.clear();
    _logHistory.clear();
    final baseTime = DateTime.now().subtract(const Duration(minutes: 55));

    for (int i = 0; i < 11; i++) {
      final tick = CGMTick(
        timestamp: baseTime.add(Duration(minutes: i * 5)),
        cgm: glucose,
        bolus: 0.0,
        carbs: 0.0,
        basal: 1.0,
      );
      await _handleIncomingTick(tick);
    }
    _lastManualEntryTime = DateTime.now();
  }

  /// Triggers a physiological risk scenario in the internal simulator.
  void triggerSimulatorScenario(SimScenario scenario) {
    if (_dataSourceMode != DataSourceMode.inbuiltSimulator) return;
    if (_repository is DummyCgmService) {
      (_repository as DummyCgmService).triggerScenario(scenario);
      notifyListeners();
    }
  }

  /// Triggers BLE peripheral scanning for CGM transmitters.
  Future<void> scanBleDevice() async {
    if (_repository is BleCgmService) {
      await (_repository as BleCgmService).startScan();
      notifyListeners();
    }
  }

  /// Manually steps to the next 5-minute telemetry point immediately.
  void stepNow() {
    if (_dataSourceMode == DataSourceMode.inbuiltSimulator) {
      if (_pendingCarbs > 0 || _pendingBolus > 0) {
        _repository.injectCarbs(_pendingCarbs);
        _repository.injectBolus(_pendingBolus);
        _pendingCarbs = 0.0;
        _pendingBolus = 0.0;
      }
    }
    _repository.stepNow();
    _resetCountdownSeconds();
  }

  void injectBolus(double units) {
    queueMealAndInsulin(carbs: 0.0, bolus: units);
  }

  void injectCarbs(double grams) {
    queueMealAndInsulin(carbs: grams, bolus: 0.0);
  }

  /// Clears the DSP ring buffer and resets prediction state.
  void resetBuffer() {
    _incomingTickQueue.clear();
    _signalProcessor.clear();
    _logHistory.clear();
    _pendingCarbs = 0.0;
    _pendingBolus = 0.0;
    _latestResult = _dataSourceMode == DataSourceMode.deviceApi
        ? PredictionResult.disconnected()
        : PredictionResult.initial();
    _latestFrame = null;
    _resetCountdownSeconds();
    notifyListeners();
  }

  /// Queues incoming telemetry ticks sequentially so DSP buffer and log entries stay ordered.
  /// Warm-up ticks complete synchronously with zero microtask delay; ready ticks await inference strictly in order.
  Future<void> _handleIncomingTick(CGMTick tick) {
    _incomingTickQueue.addLast(tick);
    if (_activeTickDrainFuture != null) {
      return _activeTickDrainFuture!;
    }
    final Future<void>? drainFuture = _drainIncomingTickQueueSyncFirst();
    if (drainFuture != null) {
      late final Future<void> tracked;
      tracked = drainFuture.whenComplete(() {
        if (identical(_activeTickDrainFuture, tracked)) {
          _activeTickDrainFuture = null;
        }
      });
      _activeTickDrainFuture = tracked;
      return tracked;
    }
    return Future<void>.value();
  }

  Future<void>? _drainIncomingTickQueueSyncFirst() {
    while (_incomingTickQueue.isNotEmpty) {
      if (_isDisposed) {
        _incomingTickQueue.clear();
        return null;
      }
      final tick = _incomingTickQueue.removeFirst();
      final prepared = _prepareTickFrame(tick);
      if (!prepared.frame.isReady) {
        _commitEvaluatedTick(
          tick: prepared.effectiveTick,
          frame: prepared.frame,
          probNormal: 1.0,
          probHypo: 0.0,
          probHyper: 0.0,
        );
      } else {
        return _continueDrainAsync(prepared.effectiveTick, prepared.frame);
      }
    }
    return null;
  }

  Future<void> _continueDrainAsync(CGMTick firstEffectiveTick, ProcessedFrame firstFrame) async {
    CGMTick? effectiveTick = firstEffectiveTick;
    ProcessedFrame? frame = firstFrame;

    while (effectiveTick != null && frame != null) {
      if (_isDisposed) {
        _incomingTickQueue.clear();
        return;
      }
      if (frame.isReady) {
        final List<double> probs = await _inferenceEngine.predict(
          frame.temporalTensor,
          frame.staticTensor,
        );
        if (_isDisposed) return;
        _commitEvaluatedTick(
          tick: effectiveTick,
          frame: frame,
          probNormal: probs[0],
          probHypo: probs[1],
          probHyper: probs[2],
        );
      } else {
        _commitEvaluatedTick(
          tick: effectiveTick,
          frame: frame,
          probNormal: 1.0,
          probHypo: 0.0,
          probHyper: 0.0,
        );
      }

      if (_incomingTickQueue.isEmpty) {
        break;
      }
      final nextRaw = _incomingTickQueue.removeFirst();
      final prepared = _prepareTickFrame(nextRaw);
      effectiveTick = prepared.effectiveTick;
      frame = prepared.frame;
    }
  }

  ({CGMTick effectiveTick, ProcessedFrame frame}) _prepareTickFrame(CGMTick tick) {
    CGMTick effectiveTick = tick;

    // In deviceApi mode, merge queued carbs and bolus into the incoming tick
    if (_dataSourceMode == DataSourceMode.deviceApi && (_pendingCarbs > 0 || _pendingBolus > 0)) {
      effectiveTick = CGMTick(
        timestamp: tick.timestamp,
        cgm: tick.cgm,
        bolus: tick.bolus + _pendingBolus,
        carbs: tick.carbs + _pendingCarbs,
        basal: tick.basal,
      );
      _pendingCarbs = 0.0;
      _pendingBolus = 0.0;
    } else if (_dataSourceMode == DataSourceMode.inbuiltSimulator) {
      // In simulator mode, when a tick is received that consumed the queued values, reset pending
      if (tick.carbs > 0 || tick.bolus > 0) {
        _pendingCarbs = 0.0;
        _pendingBolus = 0.0;
      }
    }

    // Process tick through DSP pipeline with patient baseline normalization stats
    final frame = _signalProcessor.processTick(
      effectiveTick,
      age: _age,
      bmi: _bmi,
      calibratedIsf: _calibratedIsf,
      baselineCgmMean: _baselineCgmMean,
      baselineCgmStd: _baselineCgmStd,
      baselineIobMean: _baselineIobMean,
      baselineIobStd: _baselineIobStd,
      baselineCobMean: _baselineCobMean,
      baselineCobStd: _baselineCobStd,
    );
    _latestFrame = frame;
    return (effectiveTick: effectiveTick, frame: frame);
  }

  void _commitEvaluatedTick({
    required CGMTick tick,
    required ProcessedFrame frame,
    required double probNormal,
    required double probHypo,
    required double probHyper,
  }) {
    // Single Source of Truth: Deterministic Clinical Guardrail + ONNX Threshold Classification
    final RiskStatus evaluatedStatus = evaluateClinicalStatus(
      currentCgm: frame.currentCgm,
      bufferCount: frame.bufferCount,
      probNormal: probNormal,
      probHypo: probHypo,
      probHyper: probHyper,
      hypoThreshold: _hypoThreshold,
      hyperThreshold: _hyperThreshold,
    );

    _latestResult = PredictionResult(
      status: evaluatedStatus,
      probNormal: probNormal,
      probHypo: probHypo,
      probHyper: probHyper,
      currentCgm: frame.currentCgm,
      velocityMgDlPerMin: frame.velocity,
      currentIob: frame.currentIob,
      currentCob: frame.currentCob,
      bufferCount: frame.bufferCount,
    );

    _logHistory.add(
      TickLogEntry(
        tick: tick,
        status: evaluatedStatus,
        probNormal: probNormal,
        probHypo: probHypo,
        probHyper: probHyper,
      ),
    );
    while (_logHistory.length > SignalProcessor.maxCapacity) {
      _logHistory.removeAt(0);
    }

    notifyListeners();
  }

  /// Single Source of Truth clinical decision hierarchy:
  /// 1. Current glucose < 70.0 -> RiskStatus.activeHypo (deterministic safety guardrail)
  /// 2. Current glucose > 180.0 -> RiskStatus.activeHyper (deterministic safety guardrail)
  /// 3. Buffer < 11 ticks -> RiskStatus.warmingUp
  /// 4. ONNX probabilities (strict clinical thresholds, never max-probability selection):
  ///    - probHypo >= hypoThreshold -> RiskStatus.hypoRisk (overrides hyper)
  ///    - probHyper >= hyperThreshold -> RiskStatus.hyperRisk
  ///    - Else -> RiskStatus.normal
  static RiskStatus evaluateClinicalStatus({
    required double currentCgm,
    required int bufferCount,
    required double probNormal,
    required double probHypo,
    required double probHyper,
    double hypoThreshold = defaultHypoThreshold,
    double hyperThreshold = defaultHyperThreshold,
  }) {
    if (currentCgm < 70.0) {
      return RiskStatus.activeHypo;
    }
    if (currentCgm > 180.0) {
      return RiskStatus.activeHyper;
    }
    if (bufferCount < SignalProcessor.minWarmupTicks) {
      return RiskStatus.warmingUp;
    }
    return classifyProbabilities(
      probNormal,
      probHypo,
      probHyper,
      hypoThreshold: hypoThreshold,
      hyperThreshold: hyperThreshold,
    );
  }

  /// Exact Clinical Probability Classification Logic with Hypo Priority Override:
  /// - If probHypo >= hypoThreshold -> RiskStatus.hypoRisk (evaluated first, overriding hyper)
  /// - Else if probHyper >= hyperThreshold -> RiskStatus.hyperRisk
  /// - Else -> RiskStatus.normal
  static RiskStatus classifyProbabilities(
    double probNormal,
    double probHypo,
    double probHyper, {
    double hypoThreshold = defaultHypoThreshold,
    double hyperThreshold = defaultHyperThreshold,
  }) {
    if (probHypo >= hypoThreshold) {
      return RiskStatus.hypoRisk;
    }
    if (probHyper >= hyperThreshold) {
      return RiskStatus.hyperRisk;
    }
    return RiskStatus.normal;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _incomingTickQueue.clear();
    _countdownTimer?.cancel();
    _tickSub?.cancel();
    _repository.dispose();
    _inferenceEngine.dispose();
    super.dispose();
  }
}
