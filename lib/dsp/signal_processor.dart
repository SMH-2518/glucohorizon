import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import '../models/cgm_tick.dart';

/// Output payload from the Dart DSP signal processing pipeline.
class ProcessedFrame {
  final bool isReady;
  final double currentCgm;
  final double velocity;
  final String trendLabel;
  final double currentIob;
  final double currentCob;
  final int bufferCount;
  final Float32List temporalTensor; // Length 18 (1 * 6 * 3)
  final Float32List staticTensor;   // Length 5 (1 * 5)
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
    required List<DateTime> timestamps,
  }) {
    return ProcessedFrame(
      isReady: false,
      currentCgm: cgm,
      velocity: velocity,
      trendLabel: trend,
      currentIob: 0.0,
      currentCob: 0.0,
      bufferCount: count,
      temporalTensor: Float32List(18),
      staticTensor: Float32List(5),
      smoothedHistory: List<double>.from(rawHistory),
      rawHistory: rawHistory,
      iobHistory: List<double>.filled(count, 0.0),
      cobHistory: List<double>.filled(count, 0.0),
      timestamps: timestamps,
    );
  }
}

/// Digital Signal Processor (DSP) executing exact physiological filtering,
/// pharmacokinetics modeling, and input tensor standardization in pure Dart.
class SignalProcessor {
  /// Maximum capacity of rolling ring buffer (48 ticks * 5 min = 4 hours).
  static const int maxCapacity = 48;

  /// Minimum ticks required before Savitzky-Golay FIR convolution is active.
  static const int minWarmupTicks = 11;

  /// Past steps extracted for temporal conditioning tensor.
  static const int pastSteps = 6;

  /// Exact 11-point Savitzky-Golay (window=11, poly=2) symmetric FIR filter weights.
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

  /// Exponential Moving Average alpha constants matching Pandas `ewm(halflife=h).mean()`:
  /// alpha = 1.0 - exp(ln(0.5) / halflife)
  static final double alphaIob = 1.0 - math.exp(math.log(0.5) / 12.0); // Halflife = 12 ticks
  static final double alphaCob = 1.0 - math.exp(math.log(0.5) / 18.0); // Halflife = 18 ticks

  /// Standard deviation flooring bounds to eliminate zero-division instability.
  static const double minStdCgm = 5.0;
  static const double minStdIob = 0.1;
  static const double minStdCob = 1.0;

  /// Patient long-term cohort baseline statistics matching multi-week training distribution.
  static const double defaultBaselineCgmMean = 140.0;
  static const double defaultBaselineCgmStd = 45.0;
  static const double defaultBaselineIobMean = 0.08;
  static const double defaultBaselineIobStd = 0.20;
  static const double defaultBaselineCobMean = 1.20;
  static const double defaultBaselineCobStd = 3.50;

  final Queue<CGMTick> _buffer = Queue<CGMTick>();

  int get bufferCount => _buffer.length;
  List<CGMTick> get currentBuffer => List<CGMTick>.unmodifiable(_buffer);

  void clear() {
    _buffer.clear();
  }

  /// Appends a new discrete telemetry tick to the ring buffer and processes the frame.
  ProcessedFrame processTick(
    CGMTick tick, {
    double age = 22.0,
    double bmi = 22.0,
    double calibratedIsf = -0.950,
    double baselineCgmMean = defaultBaselineCgmMean,
    double baselineCgmStd = defaultBaselineCgmStd,
    double baselineIobMean = defaultBaselineIobMean,
    double baselineIobStd = defaultBaselineIobStd,
    double baselineCobMean = defaultBaselineCobMean,
    double baselineCobStd = defaultBaselineCobStd,
  }) {
    // 1. Thread-safe O(1) buffer append and eviction enforcing fixed maximum capacity
    _buffer.addLast(tick);
    while (_buffer.length > maxCapacity) {
      _buffer.removeFirst();
    }

    final int count = _buffer.length;
    final List<CGMTick> bufferList = _buffer.toList(growable: false);

    // 2. Compute Velocity (mg/dL per minute) across last 2 ticks
    double velocity = 0.0;
    if (count >= 2) {
      final double currCgm = bufferList[count - 1].cgm;
      final double prevCgm = bufferList[count - 2].cgm;
      velocity = (currCgm - prevCgm) / 5.0;
    }

    final String trendLabel = mapVelocityToTrend(velocity);
    final double latestCgm = bufferList.last.cgm;
    final rawHistory = bufferList.map((t) => t.cgm).toList(growable: false);
    final timestamps = bufferList.map((t) => t.timestamp).toList(growable: false);

    // 3. Warm-up Guardrail: If buffer has < 11 ticks, return not ready
    if (count < minWarmupTicks) {
      return ProcessedFrame.warmingUp(
        count: count,
        cgm: latestCgm,
        velocity: velocity,
        trend: trendLabel,
        rawHistory: rawHistory,
        timestamps: timestamps,
      );
    }

    // 4. Savitzky-Golay Filter with Clamped/Edge Padding
    final List<double> smoothedHistory = applySavgolFilter(rawHistory);

    // 5. Pharmacokinetics EMA for IOB and COB
    final List<double> bolusHistory = bufferList.map((t) => t.bolus).toList(growable: false);
    final List<double> carbsHistory = bufferList.map((t) => t.carbs).toList(growable: false);
    final List<double> iobHistory = computeEma(bolusHistory, alphaIob);
    final List<double> cobHistory = computeEma(carbsHistory, alphaCob);

    // 6. Patient Long-Term Baseline Standardization (prevents 4-hour rolling washout)
    final double meanCgm = baselineCgmMean;
    final double meanIob = baselineIobMean;
    final double meanCob = baselineCobMean;

    final double stdCgm = math.max(baselineCgmStd, minStdCgm);
    final double stdIob = math.max(baselineIobStd, minStdIob);
    final double stdCob = math.max(baselineCobStd, minStdCob);

    // 7. Extract the last 6 ticks and flatten row-major into Float32List(18)
    final Float32List temporalTensor = Float32List(18);
    final int startIndex = count - pastSteps;

    for (int step = 0; step < pastSteps; step++) {
      final int idx = startIndex + step;
      final double normCgm = ((smoothedHistory[idx] - meanCgm) / stdCgm).clamp(-5.0, 5.0);
      final double normIob = ((iobHistory[idx] - meanIob) / stdIob).clamp(-5.0, 5.0);
      final double normCob = ((cobHistory[idx] - meanCob) / stdCob).clamp(-5.0, 5.0);

      final int offset = step * 3;
      temporalTensor[offset + 0] = normCgm;
      temporalTensor[offset + 1] = normIob;
      temporalTensor[offset + 2] = normCob;
    }

    // 8. Static Conditioning Array (Float32List(5), shape [1, 5])
    final DateTime latestTimestamp = bufferList.last.timestamp;
    final double currentHour = latestTimestamp.hour +
        (latestTimestamp.minute / 60.0) +
        (latestTimestamp.second / 3600.0);

    final Float32List staticTensor = Float32List(5);
    staticTensor[0] = ((age - 40.0) / 15.0).clamp(-3.0, 3.0);
    staticTensor[1] = ((bmi - 25.0) / 5.0).clamp(-3.0, 3.0);
    staticTensor[2] = calibratedIsf.clamp(-3.0, 3.0);
    staticTensor[3] = math.sin(2.0 * math.pi * currentHour / 24.0);
    staticTensor[4] = math.cos(2.0 * math.pi * currentHour / 24.0);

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

  /// Maps numerical velocity in mg/dL per minute to standardized clinical trend arrows.
  static String mapVelocityToTrend(double velocity) {
    if (velocity <= -1.5) {
      return '↘ Dropping Fast';
    } else if (velocity <= -0.5) {
      return '↘ Falling';
    } else if (velocity < 0.5) {
      return '→ Stable';
    } else if (velocity < 1.5) {
      return '↗ Rising';
    } else {
      return '↗ Rising Fast';
    }
  }

  /// Convolves the 1D signal with symmetric 11-tap Savitzky-Golay coefficients
  /// using clamped/edge padding at boundaries to guarantee zero edge-drop artifacts.
  static List<double> applySavgolFilter(List<double> signal) {
    final int n = signal.length;
    if (n == 0) return [];

    final List<double> smoothed = List<double>.filled(n, 0.0);
    const int halfWindow = 5; // Window = 11, half = 5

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

  /// Calculates recursive Exponential Moving Average (EMA) for pharmacological pools.
  ///
  /// Initial condition `runningEma = 0.0`, then `ema[t] = (val[t] * alpha) + (ema[t - 1] * (1 - alpha))`.
  /// For an acute unit pulse at t=0, this matches the exact analytical decay `val * alpha * (1 - alpha)^k`.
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
