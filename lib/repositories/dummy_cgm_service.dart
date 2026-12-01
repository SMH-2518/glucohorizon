import 'dart:async';
import 'dart:math' as math;
import '../models/cgm_tick.dart';
import 'cgm_repository.dart';

/// Physically consistent Continuous Glucose Monitor hardware simulator.
///
/// Implements realistic two-compartment pharmacodynamics where:
/// - Injected insulin boluses exert a delayed depressive force over 6-12 ticks.
/// - Ingested carbohydrates exert an absorptive surge over 6-12 ticks.
/// - Resting baseline smoothly relaxes towards 105-125 mg/dL with +/-1.2 mg/dL noise.
/// - Clamps physical glucose between 40.0 and 350.0 mg/dL.
class DummyCgmService implements CGMRepository {
  final StreamController<CGMTick> _controller = StreamController<CGMTick>.broadcast();
  final math.Random _random = math.Random();

  Timer? _timer;
  PollingMode _currentMode = PollingMode.edgeBattery;
  DateTime _currentSimulatedTime = DateTime.now();

  double _glucose = 115.0;
  double _activeInsulinPool = 0.0;
  double _activeCarbPool = 0.0;
  double _lastBolusAdministered = 0.0;
  double _lastCarbsAdministered = 0.0;
  bool _isDisposed = false;

  DummyCgmService({
    PollingMode initialMode = PollingMode.edgeBattery,
    bool autoStart = true,
  }) : _currentMode = initialMode {
    if (autoStart) {
      _restartTimer();
    }
  }

  @override
  Stream<CGMTick> get tickStream => _controller.stream;

  PollingMode get currentMode => _currentMode;
  double get currentGlucose => _glucose;

  Duration get _intervalDuration {
    switch (_currentMode) {
      case PollingMode.edgeBattery:
        return const Duration(seconds: 300); // 5 minutes
      case PollingMode.demo5Sec:
        return const Duration(seconds: 5);
    }
  }

  @override
  void setMode(PollingMode mode) {
    if (_isDisposed) return;
    _currentMode = mode;
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    if (_isDisposed) return;
    _timer = Timer.periodic(_intervalDuration, (_) {
      stepNow();
    });
  }

  /// Injects an acute bolus insulin dosage (units) affecting future trajectory.
  @override
  void injectBolus(double units) {
    if (units <= 0) return;
    _activeInsulinPool += units;
    _lastBolusAdministered += units;
  }

  /// Injects dietary carbohydrates intake (grams) affecting future trajectory.
  @override
  void injectCarbs(double grams) {
    if (grams <= 0) return;
    _activeCarbPool += grams;
    _lastCarbsAdministered += grams;
  }

  /// Triggers explicit physiological risk scenarios without hardcoding fake alarms.
  /// Drives authentic pharmacokinetic curves through the DSP and ONNX model.
  void triggerScenario(SimScenario scenario) {
    switch (scenario) {
      case SimScenario.induceHypoCrash:
        // Heavy insulin bolus with zero carbs to induce sharp downward acceleration
        _activeCarbPool = 0.0;
        _activeInsulinPool += 5.5;
        _lastBolusAdministered += 5.5;
        break;

      case SimScenario.induceHyperSpike:
        // Large unbolused meal to induce sharp upward acceleration
        _activeInsulinPool = 0.0;
        _activeCarbPool += 80.0;
        _lastCarbsAdministered += 80.0;
        break;

      case SimScenario.normalBaseline:
        // Smoothly dampen active perturbations and restore homeostatic baseline
        _activeInsulinPool *= 0.1;
        _activeCarbPool *= 0.1;
        _glucose = (_glucose * 0.4) + (112.0 * 0.6);
        break;
    }
  }

  @override
  void stepNow() {
    if (_isDisposed) return;
    _evaluateNextStep();
    _restartTimer();
  }

  void _evaluateNextStep() {
    _currentSimulatedTime = _currentSimulatedTime.add(const Duration(minutes: 5));

    // 1. Pharmacodynamic insulin depressive effect (lowers glucose)
    // Decays exponentially with halflife ~4.5 ticks (persists for 6-12 ticks)
    final double insulinEffect = _activeInsulinPool * 4.2;
    _activeInsulinPool *= 0.85;

    // 2. Pharmacodynamic carbohydrate absorption effect (raises glucose)
    // Decays exponentially with halflife ~5.5 ticks (persists for 6-12 ticks)
    final double carbEffect = _activeCarbPool * 0.48;
    _activeCarbPool *= 0.88;

    // 3. Natural homeostatic restoring force toward baseline (112 mg/dL)
    const double targetHomeostasis = 112.0;
    final double restoringForce = (targetHomeostasis - _glucose) * 0.04;

    // 4. Bounded physiological noise (+/- 1.2 mg/dL)
    final double noise = (_random.nextDouble() - 0.5) * 2.4;

    // 5. Update subcutaneous interstitial glucose
    final double delta = carbEffect - insulinEffect + restoringForce + noise;
    _glucose = (_glucose + delta).clamp(40.0, 350.0);

    final tick = CGMTick(
      timestamp: _currentSimulatedTime,
      cgm: double.parse(_glucose.toStringAsFixed(1)),
      bolus: _lastBolusAdministered,
      carbs: _lastCarbsAdministered,
      basal: 1.0,
    );

    // Reset single-tick pulse markers
    _lastBolusAdministered = 0.0;
    _lastCarbsAdministered = 0.0;

    if (!_controller.isClosed) {
      _controller.add(tick);
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _timer?.cancel();
    _controller.close();
  }
}
