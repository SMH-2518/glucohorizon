import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import '../models/cgm_tick.dart';
import '../models/patient_baseline.dart';

/// Output payload from the pure-Dart Digital Signal Processing pipeline.
class ProcessedFrame {
  final bool isReady;
  final double currentCgm;
  final double velocity;
  final String trendLabel;
  final double currentIob;
  final double currentCob;
  final int bufferCount;
  final Float32List temporalTensor; // Length 18 -> [1, 6, 3]
  final Float32List staticTensor;   // Length 5  -> [1, 5]
  final List<double> smoothedHistory;
  final List<double> rawHistory;
  final List<double> iobHistory;
  final List<double> cobHistory;
  final List<DateTime> timestamps;

  const ProcessedFrame({
    required this.isReady,
    required this.currentCgm,
    required this.velocity,
    required this.trendLabel,
    required this.currentIob,
    required this.currentCob,
    required this.bufferCount,
    required this.temporalTensor,
    required this.staticTensor,
    required this.smoothedHistory,
    required this.rawHistory,
    required this.iobHistory,
    required this.cobHistory,
    required this.timestamps,
  });

  factory ProcessedFrame.warmingUp({
    required int count,
    required double cgm,
    required double velocity,
    required String trend,
    required List<double> rawHistory,
    required List<double> iobHistory,
    required List<double> cobHistory,
    required List<DateTime> timestamps,
  }) {
    return ProcessedFrame(
      isReady: false,
      currentCgm: cgm,
      velocity: velocity,
      trendLabel: trend,
      currentIob: iobHistory.isNotEmpty ? iobHistory.last : 0.0,
      currentCob: cobHistory.isNotEmpty ? cobHistory.last : 0.0,
      bufferCount: count,
      temporalTensor: Float32List(18),
      staticTensor: Float32List(5),
      smoothedHistory: List<double>.from(rawHistory),
      rawHistory: rawHistory,
      iobHistory: iobHistory,
      cobHistory: cobHistory,
      timestamps: timestamps,
    );
  }
}

/// Pure-Dart DSP pipeline implementing Savitzky-Golay FIR filtering, recursive EMA
/// pharmacokinetics, and long-term baseline tensor standardization.
class SignalProcessor {
  static const int maxCapacity = 48; // 4 hours at 5-minute intervals
  static const int minWarmupTicks = 11;
  static const int pastSteps = 6;

  /// Exact 11-tap Savitzky-Golay (window=11, polyorder=2) coefficients.
  static const List<double> savgolWeights = [
    -0.08391608,
     0.02097902,
     0.10256410,
     0.16083916,
     0.19580420,
     0.20745921,
     0.19580420,
     0.16083916,
     0.10256410,
     0.02097902,
    -0.08391608,
  ];

  /// Recursive EMA decay coefficients matching `pandas.Series.ewm(halflife=h, adjust=False).mean()`.
  static final double alphaIob = 1.0 - math.exp(math.log(0.5) / 12.0);
  static final double alphaCob = 1.0 - math.exp(math.log(0.5) / 18.0);

  /// Standard deviation safety floors eliminating zero-variance NaNs.
  static const double minStdCgm = 5.0;
  static const double minStdIob = 0.1;
  static const double minStdCob = 1.0;

  final Queue<CGMTick> _buffer = Queue<CGMTick>();

  int get bufferCount => _buffer.length;
  List<CGMTick> get currentBuffer => List<CGMTick>.unmodifiable(_buffer);

  void clear() {
    _buffer.clear();
  }

  /// Appends a single 5-minute reading to the bounded ring buffer and emits a [ProcessedFrame].
  ProcessedFrame processTick(
    CGMTick tick, {
    required PatientBaseline baseline,
  }) {
    _buffer.addLast(tick);
    while (_buffer.length > maxCapacity) {
      _buffer.removeFirst();
    }

    return evaluateCurrentBuffer(baseline: baseline);
  }

  /// Replaces the rolling buffer with up to 48 trailing historical readings and evaluates the latest state.
  ProcessedFrame seedWindow(
    List<CGMTick> ticks, {
    required PatientBaseline baseline,
  }) {
    _buffer.clear();
    final int start = ticks.length > maxCapacity ? ticks.length - maxCapacity : 0;
    for (int i = start; i < ticks.length; i++) {
      _buffer.addLast(ticks[i]);
    }
    return evaluateCurrentBuffer(baseline: baseline);
  }

  /// Evaluates DSP features over the current ring buffer contents against [baseline].
  ProcessedFrame evaluateCurrentBuffer({required PatientBaseline baseline}) {
    final int count = _buffer.length;
    if (count == 0) {
      return ProcessedFrame.warmingUp(
        count: 0,
        cgm: 0.0,
        velocity: 0.0,
        trend: 'Steady',
        rawHistory: const [],
        iobHistory: const [],
        cobHistory: const [],
        timestamps: const [],
      );
    }

    final List<CGMTick> bufferList = _buffer.toList(growable: false);

    double velocity = 0.0;
    if (count >= 2) {
      velocity = (bufferList[count - 1].cgm - bufferList[count - 2].cgm) / 5.0;
    }
    final String trendLabel = mapVelocityToTrend(velocity);
    final double latestCgm = bufferList.last.cgm;
    final rawHistory = bufferList.map((t) => t.cgm).toList(growable: false);
    final timestamps = bufferList.map((t) => t.timestamp).toList(growable: false);

    final bolusHistory = bufferList.map((t) => t.bolus).toList(growable: false);
    final carbsHistory = bufferList.map((t) => t.carbs).toList(growable: false);
    final iobHistory = computeEma(bolusHistory, alphaIob);
    final cobHistory = computeEma(carbsHistory, alphaCob);

    if (count < minWarmupTicks) {
      return ProcessedFrame.warmingUp(
        count: count,
        cgm: latestCgm,
        velocity: velocity,
        trend: trendLabel,
        rawHistory: rawHistory,
        iobHistory: iobHistory,
        cobHistory: cobHistory,
        timestamps: timestamps,
      );
    }

    final List<double> smoothedHistory = applySavgolFilter(rawHistory);

    // Long-term cohort baseline standardization (prevents 4-hour hyper/hypo washout)
    final double stdCgm = math.max(baseline.cgmStd, minStdCgm);
    final double stdIob = math.max(baseline.iobStd, minStdIob);
    final double stdCob = math.max(baseline.cobStd, minStdCob);

    final Float32List temporalTensor = Float32List(18);
    final int startIndex = count - pastSteps;

    for (int step = 0; step < pastSteps; step++) {
      final int idx = startIndex + step;
      final double normCgm = ((smoothedHistory[idx] - baseline.cgmMean) / stdCgm).clamp(-5.0, 5.0);
      final double normIob = ((iobHistory[idx] - baseline.iobMean) / stdIob).clamp(-5.0, 5.0);
      final double normCob = ((cobHistory[idx] - baseline.cobMean) / stdCob).clamp(-5.0, 5.0);

      final int offset = step * 3;
      temporalTensor[offset + 0] = normCgm;
      temporalTensor[offset + 1] = normIob;
      temporalTensor[offset + 2] = normCob;
    }

    final Float32List staticTensor = buildStaticTensor(
      timestamp: bufferList.last.timestamp,
      age: baseline.age,
      bmi: baseline.bmi,
      internalIsf: baseline.internalIsf,
    );

    return ProcessedFrame(
      isReady: true,
      currentCgm: latestCgm,
      velocity: velocity,
      trendLabel: trendLabel,
      currentIob: iobHistory.last,
      currentCob: cobHistory.last,
      bufferCount: count,
      temporalTensor: temporalTensor,
      staticTensor: staticTensor,
      smoothedHistory: smoothedHistory,
      rawHistory: rawHistory,
      iobHistory: iobHistory,
      cobHistory: cobHistory,
      timestamps: timestamps,
    );
  }

  /// Constructs the `[1, 5]` FiLM static conditioning tensor for inference or calibration.
  static Float32List buildStaticTensor({
    required DateTime timestamp,
    required double age,
    required double bmi,
    required double internalIsf,
  }) {
    final double currentHour = timestamp.hour +
        (timestamp.minute / 60.0) +
        (timestamp.second / 3600.0);

    final Float32List staticTensor = Float32List(5);
    staticTensor[0] = ((age - 40.0) / 15.0).clamp(-3.0, 3.0);
    staticTensor[1] = ((bmi - 25.0) / 5.0).clamp(-3.0, 3.0);
    staticTensor[2] = internalIsf.clamp(-3.0, 3.0);
    staticTensor[3] = math.sin(2.0 * math.pi * currentHour / 24.0);
    staticTensor[4] = math.cos(2.0 * math.pi * currentHour / 24.0);
    return staticTensor;
  }

  /// Maps numerical glucose velocity (mg/dL/min) into patient-friendly trend labels.
  static String mapVelocityToTrend(double velocity) {
    if (velocity <= -1.5) return 'Falling Fast';
    if (velocity <= -0.5) return 'Falling';
    if (velocity < 0.5) return 'Steady';
    if (velocity < 1.5) return 'Rising';
    return 'Rising Fast';
  }

  /// Convolves a 1D signal with symmetric 11-tap Savitzky-Golay coefficients using clamped padding.
  static List<double> applySavgolFilter(List<double> signal) {
    final int n = signal.length;
    if (n == 0) return [];

    final List<double> smoothed = List<double>.filled(n, 0.0);
    const int halfWindow = 5;

    for (int i = 0; i < n; i++) {
      double acc = 0.0;
      for (int k = -halfWindow; k <= halfWindow; k++) {
        final int sampleIndex = (i + k).clamp(0, n - 1);
        acc += signal[sampleIndex] * savgolWeights[k + halfWindow];
      }
      smoothed[i] = acc;
    }
    return smoothed;
  }

  /// Calculates recursive Exponential Moving Average (`ewm(halflife=h, adjust=False).mean()`).
  static List<double> computeEma(List<double> values, double alpha) {
    final int n = values.length;
    if (n == 0) return [];

    final List<double> ema = List<double>.filled(n, 0.0);
    double running = 0.0;
    for (int i = 0; i < n; i++) {
      running = (values[i] * alpha) + (running * (1.0 - alpha));
      ema[i] = running;
    }
    return ema;
  }
}
