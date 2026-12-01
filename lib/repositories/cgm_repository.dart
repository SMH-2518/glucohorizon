import '../models/cgm_tick.dart';

/// Explicit 3-mode data source selection architecture.
enum DataSourceMode {
  /// Internal physiological microcontroller simulator.
  inbuiltSimulator,

  /// Pure manual 5-minute telemetry entry (simulator timers completely off).
  manualInput,

  /// Real CGM hardware via BLE GATT or Android Health Connect.
  deviceApi,
}

/// Physiological risk simulation scenarios executed via real pharmacodynamics.
enum SimScenario {
  /// Dampens perturbations and smoothly relaxes to homeostatic 110 mg/dL.
  normalBaseline,

  /// Injects heavy insulin bolus (5.5U) driving sharp downward glucose acceleration.
  induceHypoCrash,

  /// Injects unbolused high-carb meal (80g) driving sharp upward glucose acceleration.
  induceHyperSpike,
}

/// Connection state for physical BLE CGM hardware transmitters.
enum DeviceConnectionState {
  disconnected,
  scanning,
  connected,
}

/// Supported cadence polling modes for CGM telemetry ingestion.
enum PollingMode {
  /// Clinical power-saving cadence: 1 tick every 300 seconds (5 minutes).
  edgeBattery,

  /// Fast-forward testing cadence: 1 tick every 5 seconds.
  demo5Sec,
}

/// Abstract contract for Continuous Glucose Monitor telemetry repositories.
abstract class CGMRepository {
  /// Asynchronous stream of discrete CGM telemetry ticks.
  Stream<CGMTick> get tickStream;

  /// Immediately triggers emission of the next simulated 5-minute telemetry tick.
  void stepNow();

  /// Changes the periodic polling interval between edgeBattery (300s) and demo5Sec (5s).
  void setMode(PollingMode mode);

  /// Injects an acute bolus insulin dosage (units) affecting future trajectory.
  void injectBolus(double units);

  /// Injects dietary carbohydrates intake (grams) affecting future trajectory.
  void injectCarbs(double grams);

  /// Disposes active timers, streams, and resources.
  void dispose();
}
