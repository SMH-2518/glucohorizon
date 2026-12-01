/// Immutable Continuous Glucose Monitor telemetry tick representation.
class CGMTick {
  final DateTime timestamp;
  final double cgm;
  final double bolus;
  final double carbs;
  final double basal;

  const CGMTick({
    required this.timestamp,
    required this.cgm,
    required this.bolus,
    required this.carbs,
    required this.basal,
  });

  @override
  String toString() {
    return 'CGMTick(timestamp: $timestamp, cgm: $cgm, bolus: $bolus, carbs: $carbs, basal: $basal)';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CGMTick &&
          runtimeType == other.runtimeType &&
          timestamp == other.timestamp &&
          cgm == other.cgm &&
          bolus == other.bolus &&
          carbs == other.carbs &&
          basal == other.basal;

  @override
  int get hashCode =>
      timestamp.hashCode ^
      cgm.hashCode ^
      bolus.hashCode ^
      carbs.hashCode ^
      basal.hashCode;
}
