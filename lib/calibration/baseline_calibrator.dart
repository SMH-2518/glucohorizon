import 'dart:math' as math;
import 'dart:typed_data';
import '../dsp/signal_processor.dart';
import '../inference/inference_engine.dart';
import '../models/cgm_tick.dart';
import '../models/patient_baseline.dart';

class _CalibrationSample {
  final Float32List temporal;
  final DateTime timestamp;
  final int label; // 0 = Normal, 1 = Hypo, 2 = Hyper

  const _CalibrationSample({
    required this.temporal,
    required this.timestamp,
    required this.label,
  });
}

/// Computes long-term patient baselines and F1-guardrailed scalar calibration
/// from synced 60-day history or general adult cohort defaults.
class BaselineCalibrator {
  static const int futureSteps = 6; // 30-minute forecast horizon
  static const double hypoCutoff = 75.0; // Predictive 5 mg/dL early-warning margin
  static const double hyperCutoff = 180.0;
  static const double lockedThreshold = 0.55;
  static const double maxGuardrailDrop = 0.05;

  /// Builds a locked General Adult Baseline for manual tracking or uncalibrated starts.
  static PatientBaseline buildGeneralBaseline({
    double age = 30.0,
    double bmi = 23.0,
    double dailyBasalPerHr = 1.0,
  }) {
    return PatientBaseline.generalAdult(
      age: age,
      bmi: bmi,
      dailyBasalPerHr: dailyBasalPerHr,
    );
  }

  /// Generates 11 neutral baseline readings spaced 5 minutes apart ending before [anchorTime],
  /// silently priming the 11-tap Savitzky-Golay filter so Manual mode forecasts on first check-in.
  static List<CGMTick> buildNeutralPrimerTicks(
    double initialCgm, {
    double basalRate = 1.0,
    DateTime? anchorTime,
  }) {
    final end = anchorTime ?? DateTime.now();
    final safeCgm = initialCgm.clamp(40.0, 400.0);
    return List<CGMTick>.generate(SignalProcessor.minWarmupTicks, (i) {
      final minutesBack = (SignalProcessor.minWarmupTicks - i) * 5;
      return CGMTick(
        timestamp: end.subtract(Duration(minutes: minutesBack)),
        cgm: safeCgm,
        bolus: 0.0,
        carbs: 0.0,
        basal: basalRate,
      );
    });
  }

  /// Extracts true multi-month baseline statistics and executes bounded 1D `ISF`
  /// calibration with F1 Dual-Guardrail rollback across up to 120 sampled windows.
  static Future<PatientBaseline> calibrateFromHistory(
    List<CGMTick> history,
    InferenceEngine engine, {
    double age = 30.0,
    double bmi = 23.0,
    int maxValidationWindows = 120,
  }) async {
    if (history.length < SignalProcessor.minWarmupTicks + futureSteps) {
      return buildGeneralBaseline(age: age, bmi: bmi);
    }

    final int n = history.length;
    final rawCgm = List<double>.generate(n, (i) => history[i].cgm, growable: false);
    final smoothedCgm = SignalProcessor.applySavgolFilter(rawCgm);
    final iobSeries = SignalProcessor.computeEma(
      history.map((t) => t.bolus).toList(growable: false),
      SignalProcessor.alphaIob,
    );
    final cobSeries = SignalProcessor.computeEma(
      history.map((t) => t.carbs).toList(growable: false),
      SignalProcessor.alphaCob,
    );

    final cgmStats = _computeMeanAndStd(smoothedCgm);
    final iobStats = _computeMeanAndStd(iobSeries);
    final cobStats = _computeMeanAndStd(cobSeries);

    final double stdCgm = math.max(cgmStats.std, SignalProcessor.minStdCgm);
    final double stdIob = math.max(iobStats.std, SignalProcessor.minStdIob);
    final double stdCob = math.max(cobStats.std, SignalProcessor.minStdCob);

    final sortedBasal = history.map((t) => t.basal).toList()..sort();
    final double medianBasal = sortedBasal[sortedBasal.length ~/ 2];
    final double basalProxy = ((medianBasal - 1.0) / 1.0).clamp(-3.0, 3.0);

    // Determine distinct chronological days covered by synced history
    final int syncedDays = math.max(
      1,
      (history.last.timestamp.difference(history.first.timestamp).inHours / 24.0).round(),
    );

    // Sample up to 120 chronological validation windows evenly across the history
    final int firstValidIdx = SignalProcessor.minWarmupTicks - 1;
    final int lastValidIdx = n - futureSteps - 1;
    final int totalValid = lastValidIdx - firstValidIdx + 1;
    final int stepStride = math.max(1, totalValid ~/ maxValidationWindows);

    final samples = <_CalibrationSample>[];
    int adverseCount = 0;

    for (int idx = firstValidIdx; idx <= lastValidIdx && samples.length < maxValidationWindows; idx += stepStride) {
      final temporal = Float32List(18);
      final int startIdx = idx - SignalProcessor.pastSteps + 1;
      for (int s = 0; s < SignalProcessor.pastSteps; s++) {
        final int pos = startIdx + s;
        temporal[s * 3 + 0] = ((smoothedCgm[pos] - cgmStats.mean) / stdCgm).clamp(-5.0, 5.0);
        temporal[s * 3 + 1] = ((iobSeries[pos] - iobStats.mean) / stdIob).clamp(-5.0, 5.0);
        temporal[s * 3 + 2] = ((cobSeries[pos] - cobStats.mean) / stdCob).clamp(-5.0, 5.0);
      }

      double futureMin = double.infinity;
      double futureMax = double.negativeInfinity;
      for (int f = 1; f <= futureSteps; f++) {
        final double v = history[idx + f].cgm;
        if (v < futureMin) futureMin = v;
        if (v > futureMax) futureMax = v;
      }

      int label = 0;
      if (futureMin < hypoCutoff) {
        label = 1;
        adverseCount++;
      } else if (futureMax > hyperCutoff) {
        label = 2;
        adverseCount++;
      }

      samples.add(_CalibrationSample(
        temporal: temporal,
        timestamp: history[idx].timestamp,
        label: label,
      ));
    }

    double selectedIsf = basalProxy;
    String sourceLabel = '60-Day History Sync';

    // Dual-event trigger: skip calibration if insufficient adverse windows exist
    if (adverseCount >= 20 && samples.isNotEmpty) {
      await engine.init();

      final candidates = <double>{
        for (final delta in [-0.6, -0.4, -0.2, 0.0, 0.2, 0.4, 0.6])
          double.parse((basalProxy + delta).clamp(-2.0, 1.5).toStringAsFixed(3)),
      }.toList();

      final baseScore = await _scoreCandidate(basalProxy, samples, engine, age: age, bmi: bmi);
      double bestCombined = (baseScore.hypoF1 + baseScore.hyperF1) / 2.0;

      for (final cand in candidates) {
        if ((cand - basalProxy).abs() < 1e-6) continue;
        final score = await _scoreCandidate(cand, samples, engine, age: age, bmi: bmi);

        // F1 Dual-Guardrail: reject any candidate degrading Hypo F1 or Hyper F1 by > 0.05
        final bool hypoDegraded = score.hypoF1 < (baseScore.hypoF1 - maxGuardrailDrop);
        final bool hyperDegraded = score.hyperF1 < (baseScore.hyperF1 - maxGuardrailDrop);
        if (hypoDegraded || hyperDegraded) {
          continue;
        }

        final double combined = (score.hypoF1 + score.hyperF1) / 2.0;
        if (combined > bestCombined + 1e-4) {
          bestCombined = combined;
          selectedIsf = cand;
        }
      }

      sourceLabel = (selectedIsf == basalProxy)
          ? '60-Day History (Baseline Guarded)'
          : '60-Day Personalized Baseline';
    }

    return PatientBaseline(
      cgmMean: double.parse(cgmStats.mean.toStringAsFixed(2)),
      cgmStd: double.parse(stdCgm.toStringAsFixed(2)),
      iobMean: double.parse(iobStats.mean.toStringAsFixed(4)),
      iobStd: double.parse(stdIob.toStringAsFixed(4)),
      cobMean: double.parse(cobStats.mean.toStringAsFixed(4)),
      cobStd: double.parse(stdCob.toStringAsFixed(4)),
      age: age,
      bmi: bmi,
      internalIsf: selectedIsf,
      hypoThreshold: lockedThreshold,
      hyperThreshold: lockedThreshold,
      baselineSource: sourceLabel,
      historyDaysSynced: syncedDays,
    );
  }

  static Future<({double hypoF1, double hyperF1})> _scoreCandidate(
    double candidateIsf,
    List<_CalibrationSample> samples,
    InferenceEngine engine, {
    required double age,
    required double bmi,
  }) async {
    int tpHypo = 0, fpHypo = 0, fnHypo = 0;
    int tpHyper = 0, fpHyper = 0, fnHyper = 0;

    for (final s in samples) {
      final staticTensor = SignalProcessor.buildStaticTensor(
        timestamp: s.timestamp,
        age: age,
        bmi: bmi,
        internalIsf: candidateIsf,
      );
      final probs = await engine.predict(s.temporal, staticTensor);

      // Strict clinical precedence thresholding (never max-probability)
      int pred = 0;
      if (probs[1] >= lockedThreshold) {
        pred = 1;
      } else if (probs[2] >= lockedThreshold) {
        pred = 2;
      }

      if (s.label == 1) {
        if (pred == 1) {
          tpHypo++;
        } else {
          fnHypo++;
        }
      } else if (pred == 1) {
        fpHypo++;
      }

      if (s.label == 2) {
        if (pred == 2) {
          tpHyper++;
        } else {
          fnHyper++;
        }
      } else if (pred == 2) {
        fpHyper++;
      }
    }

    return (
      hypoF1: _computeF1(tpHypo, fpHypo, fnHypo),
      hyperF1: _computeF1(tpHyper, fpHyper, fnHyper),
    );
  }

  static double _computeF1(int tp, int fp, int fn) {
    final denom = (2 * tp) + fp + fn;
    if (denom == 0) return 1.0; // No true or false events for this class
    return (2.0 * tp) / denom;
  }

  static ({double mean, double std}) _computeMeanAndStd(List<double> values) {
    if (values.isEmpty) return (mean: 0.0, std: 0.0);
    double sum = 0.0;
    for (int i = 0; i < values.length; i++) {
      sum += values[i];
    }
    final double mean = sum / values.length;
    double sqSum = 0.0;
    for (int i = 0; i < values.length; i++) {
      final d = values[i] - mean;
      sqSum += d * d;
    }
    return (mean: mean, std: math.sqrt(sqSum / values.length));
  }
}
