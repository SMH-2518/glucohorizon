/// Immutable patient metabolic baseline and locked clinical decision parameters.
///
/// Computed automatically from 60-day history synchronization or initialized from
/// validated general adult cohort parameters. Exposed read-only to the UI.
class PatientBaseline {
  final double cgmMean;
  final double cgmStd;
  final double iobMean;
  final double iobStd;
  final double cobMean;
  final double cobStd;
  final double age;
  final double bmi;
  final double internalIsf;
  final double hypoThreshold;
  final double hyperThreshold;
  final String baselineSource;
  final int historyDaysSynced;

  const PatientBaseline({
    required this.cgmMean,
    required this.cgmStd,
    required this.iobMean,
    required this.iobStd,
    required this.cobMean,
    required this.cobStd,
    required this.age,
    required this.bmi,
    required this.internalIsf,
    required this.hypoThreshold,
    required this.hyperThreshold,
    required this.baselineSource,
    required this.historyDaysSynced,
  });

  factory PatientBaseline.generalAdult({
    double age = 30.0,
    double bmi = 23.0,
    double dailyBasalPerHr = 1.0,
  }) {
    final double basalProxy = ((dailyBasalPerHr - 1.0) / 1.0).clamp(-3.0, 3.0);
    return PatientBaseline(
      cgmMean: 140.0,
      cgmStd: 45.0,
      iobMean: 0.08,
      iobStd: 0.20,
      cobMean: 1.20,
      cobStd: 3.50,
      age: age,
      bmi: bmi,
      internalIsf: basalProxy,
      hypoThreshold: 0.55,
      hyperThreshold: 0.55,
      baselineSource: 'General Adult Baseline',
      historyDaysSynced: 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'cgmMean': cgmMean,
      'cgmStd': cgmStd,
      'iobMean': iobMean,
      'iobStd': iobStd,
      'cobMean': cobMean,
      'cobStd': cobStd,
      'age': age,
      'bmi': bmi,
      'internalIsf': internalIsf,
      'hypoThreshold': hypoThreshold,
      'hyperThreshold': hyperThreshold,
      'baselineSource': baselineSource,
      'historyDaysSynced': historyDaysSynced,
    };
  }

  factory PatientBaseline.fromJson(Map<String, dynamic> json) {
    return PatientBaseline(
      cgmMean: (json['cgmMean'] as num).toDouble(),
      cgmStd: (json['cgmStd'] as num).toDouble(),
      iobMean: (json['iobMean'] as num).toDouble(),
      iobStd: (json['iobStd'] as num).toDouble(),
      cobMean: (json['cobMean'] as num).toDouble(),
      cobStd: (json['cobStd'] as num).toDouble(),
      age: (json['age'] as num).toDouble(),
      bmi: (json['bmi'] as num).toDouble(),
      internalIsf: (json['internalIsf'] as num).toDouble(),
      hypoThreshold: (json['hypoThreshold'] as num).toDouble(),
      hyperThreshold: (json['hyperThreshold'] as num).toDouble(),
      baselineSource: json['baselineSource'] as String,
      historyDaysSynced: (json['historyDaysSynced'] as num).toInt(),
    );
  }
}
