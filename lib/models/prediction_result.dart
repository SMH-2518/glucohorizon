import 'cgm_tick.dart';

/// Categorical metabolic risk status classified by deterministic clinical guardrails and ONNX thresholds.
enum RiskStatus {
  disconnected,
  warmingUp,
  normal,
  hypoRisk,
  hyperRisk,
  activeHypo,
  activeHyper,
}

extension RiskStatusX on RiskStatus {
  String get displayTitle {
    switch (this) {
      case RiskStatus.disconnected:
        return 'SENSOR DISCONNECTED';
      case RiskStatus.warmingUp:
        return 'WARMING UP';
      case RiskStatus.normal:
        return 'NORMAL';
      case RiskStatus.hypoRisk:
        return 'HYPO RISK';
      case RiskStatus.hyperRisk:
        return 'HYPER RISK';
      case RiskStatus.activeHypo:
        return 'ACTIVE HYPO';
      case RiskStatus.activeHyper:
        return 'ACTIVE HYPER';
    }
  }

  String get subtitle {
    switch (this) {
      case RiskStatus.disconnected:
        return 'No physical CGM transmitter connected via BLE or Health Connect.';
      case RiskStatus.warmingUp:
        return 'Collecting baseline telemetry (11 readings required).';
      case RiskStatus.normal:
        return 'Euglycemic state projected across 30-min window.';
      case RiskStatus.hypoRisk:
        return 'Predicted drop below 70 mg/dL within next 30 minutes.';
      case RiskStatus.hyperRisk:
        return 'Predicted spike above 180 mg/dL within next 30 minutes.';
      case RiskStatus.activeHypo:
        return 'Immediate Danger: Current glucose is below 70 mg/dL.';
      case RiskStatus.activeHyper:
        return 'Hyperglycemia Active: Current glucose is above 180 mg/dL.';
    }
  }
}

/// Immutable telemetry log record pairing a CGM tick with its authoritative controller-computed status.
class TickLogEntry {
  final CGMTick tick;
  final RiskStatus status;
  final double probNormal;
  final double probHypo;
  final double probHyper;

  const TickLogEntry({
    required this.tick,
    required this.status,
    required this.probNormal,
    required this.probHypo,
    required this.probHyper,
  });

  TickLogEntry copyWith({RiskStatus? status}) {
    return TickLogEntry(
      tick: tick,
      status: status ?? this.status,
      probNormal: probNormal,
      probHypo: probHypo,
      probHyper: probHyper,
    );
  }
}

/// Comprehensive outcome bundle from the DSP pipeline and ONNX edge inference pass.
class PredictionResult {
  final RiskStatus status;
  final double probNormal;
  final double probHypo;
  final double probHyper;
  final double currentCgm;
  final double velocityMgDlPerMin;
  final double currentIob;
  final double currentCob;
  final int bufferCount;

  const PredictionResult({
    required this.status,
    required this.probNormal,
    required this.probHypo,
    required this.probHyper,
    required this.currentCgm,
    required this.velocityMgDlPerMin,
    required this.currentIob,
    required this.currentCob,
    required this.bufferCount,
  });

  factory PredictionResult.initial() {
    return const PredictionResult(
      status: RiskStatus.warmingUp,
      probNormal: 1.0,
      probHypo: 0.0,
      probHyper: 0.0,
      currentCgm: 110.0,
      velocityMgDlPerMin: 0.0,
      currentIob: 0.0,
      currentCob: 0.0,
      bufferCount: 0,
    );
  }

  factory PredictionResult.disconnected() {
    return const PredictionResult(
      status: RiskStatus.disconnected,
      probNormal: 0.0,
      probHypo: 0.0,
      probHyper: 0.0,
      currentCgm: 0.0,
      velocityMgDlPerMin: 0.0,
      currentIob: 0.0,
      currentCob: 0.0,
      bufferCount: 0,
    );
  }

  @override
  String toString() {
    return 'PredictionResult(status: $status, cgm: $currentCgm, v: $velocityMgDlPerMin, probs: [$probNormal, $probHypo, $probHyper], buffer: $bufferCount)';
  }
}
