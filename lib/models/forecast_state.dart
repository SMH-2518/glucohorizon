import 'cgm_tick.dart';

/// Authoritative two-layer clinical status shared identically across Monitor and History.
enum ClinicalStatus {
  offline,
  inRange,
  lowRisk30m,
  highRisk30m,
  lowNow,
  highNow,
}

extension ClinicalStatusX on ClinicalStatus {
  String get monitorTitle {
    switch (this) {
      case ClinicalStatus.offline:
        return 'Sensor Offline';
      case ClinicalStatus.inRange:
        return 'In Range';
      case ClinicalStatus.lowRisk30m:
        return 'Low Risk in 30m';
      case ClinicalStatus.highRisk30m:
        return 'High Risk in 30m';
      case ClinicalStatus.lowNow:
        return 'Low Glucose Now';
      case ClinicalStatus.highNow:
        return 'High Glucose Now';
    }
  }

  String get badgeLabel {
    switch (this) {
      case ClinicalStatus.offline:
        return 'Offline';
      case ClinicalStatus.inRange:
        return 'In Range';
      case ClinicalStatus.lowRisk30m:
        return 'Low Risk';
      case ClinicalStatus.highRisk30m:
        return 'High Risk';
      case ClinicalStatus.lowNow:
        return 'Low Now';
      case ClinicalStatus.highNow:
        return 'High Now';
    }
  }

  String get clinicalSubtitle {
    switch (this) {
      case ClinicalStatus.offline:
        return 'Unable to reach glucose feed. Check connection and retry.';
      case ClinicalStatus.inRange:
        return 'Glucose projected to stay within target range (70–180 mg/dL) for 30 minutes.';
      case ClinicalStatus.lowRisk30m:
        return 'Projected drop below 70 mg/dL within the next 30 minutes.';
      case ClinicalStatus.highRisk30m:
        return 'Projected rise above 180 mg/dL within the next 30 minutes.';
      case ClinicalStatus.lowNow:
        return 'Current glucose is below 70 mg/dL. Follow your low-glucose action plan.';
      case ClinicalStatus.highNow:
        return 'Current glucose is above 180 mg/dL.';
    }
  }
}

/// Live forecast output produced after DSP conditioning and on-device inference.
class ForecastResult {
  final ClinicalStatus status;
  final double currentCgm;
  final double velocityMgDlPerMin;
  final String trendLabel;
  final double currentIob;
  final double currentCob;
  final double probNormal;
  final double probHypo;
  final double probHyper;
  final int bufferCount;
  final DateTime timestamp;
  final String? errorMessage;

  const ForecastResult({
    required this.status,
    required this.currentCgm,
    required this.velocityMgDlPerMin,
    required this.trendLabel,
    required this.currentIob,
    required this.currentCob,
    required this.probNormal,
    required this.probHypo,
    required this.probHyper,
    required this.bufferCount,
    required this.timestamp,
    this.errorMessage,
  });

  factory ForecastResult.initial() {
    return ForecastResult(
      status: ClinicalStatus.inRange,
      currentCgm: 110.0,
      velocityMgDlPerMin: 0.0,
      trendLabel: 'Steady',
      currentIob: 0.0,
      currentCob: 0.0,
      probNormal: 1.0,
      probHypo: 0.0,
      probHyper: 0.0,
      bufferCount: 0,
      timestamp: DateTime.now(),
    );
  }

  factory ForecastResult.offline({String? message, ForecastResult? lastKnown}) {
    return ForecastResult(
      status: ClinicalStatus.offline,
      currentCgm: lastKnown?.currentCgm ?? 0.0,
      velocityMgDlPerMin: lastKnown?.velocityMgDlPerMin ?? 0.0,
      trendLabel: 'Unavailable',
      currentIob: lastKnown?.currentIob ?? 0.0,
      currentCob: lastKnown?.currentCob ?? 0.0,
      probNormal: 0.0,
      probHypo: 0.0,
      probHyper: 0.0,
      bufferCount: lastKnown?.bufferCount ?? 0,
      timestamp: DateTime.now(),
      errorMessage: message,
    );
  }
}

/// Telemetry history log item paired with the single-source-of-truth clinical status.
class HistoryEntry {
  final CGMTick tick;
  final ClinicalStatus status;

  const HistoryEntry({
    required this.tick,
    required this.status,
  });
}
