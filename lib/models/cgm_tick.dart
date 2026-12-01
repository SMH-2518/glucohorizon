/// Immutable 5-minute Continuous Glucose Monitor reading and meal/insulin context.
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

  factory CGMTick.fromJson(Map<String, dynamic> json) {
    final DateTime ts;
    final rawMs = json['timestamp_ms'];
    final rawIso = json['timestamp'];
    if (rawMs is int) {
      ts = DateTime.fromMillisecondsSinceEpoch(rawMs);
    } else if (rawMs is num) {
      ts = DateTime.fromMillisecondsSinceEpoch(rawMs.toInt());
    } else if (rawIso is String && rawIso.isNotEmpty) {
      ts = DateTime.parse(rawIso);
    } else {
      throw const FormatException('Reading missing valid timestamp_ms or timestamp');
    }

    return CGMTick(
      timestamp: ts,
      cgm: (json['cgm'] as num).toDouble(),
      bolus: (json['bolus'] as num? ?? 0.0).toDouble(),
      carbs: (json['carbs'] as num? ?? 0.0).toDouble(),
      basal: (json['basal'] as num? ?? 1.0).toDouble(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'timestamp_ms': timestamp.millisecondsSinceEpoch,
      'cgm': cgm,
      'bolus': bolus,
      'carbs': carbs,
      'basal': basal,
    };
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
