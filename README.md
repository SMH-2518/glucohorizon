# GlucoHorizon

An offline, on-device Android Continuous Glucose Monitoring (CGM) 30-minute metabolic risk forecasting application built in Flutter (Dart) and executed locally via **ONNX Runtime (`flutter_onnxruntime`)**.

GlucoHorizon runs a Feature-wise Linearly Modulated (**FiLM**) Gated Recurrent Unit (**GRU**) neural network entirely inside an offline Android mobile application with zero cloud dependency. It pairs a decoupled loopback HTTP Virtual CGM API pre-loaded with **60 days (17,280 readings) of synthetic 5-minute test history** and a **5-second Fast-Forward prototype clock** alongside external CGM REST support and direct 5-minute manual tracking. External CGM servers must implement the GlucoHorizon REST contract (`/v1/health`, `/v1/history`, `/v1/latest`, `/v1/events` with `X-API-Key` header authentication) or sit behind an adapter bridge (e.g., for Nightscout or Dexcom Share). On-device `BaselineCalibrator` computes long-term baseline mean/std and runs a bounded 1D `ISF` search while clinical probability thresholds remain locked at `0.55 / 0.55` on mobile (whereas `precision_recall_curve` threshold tuning runs in the offline Python calibration pipeline), and all internal parameters are locked read-only on patient screens.

---

## 1. Architecture Thesis & On-Device Mobile Guarantees

- **100% Offline Mobile Inference:** Signal smoothing, pharmacokinetic EMA tracking, 60-day baseline calibration, feature scaling, neural forward passes (`assets/cgm_model.onnx`), and clinical safety overrides execute strictly in-process on Android (`minSdk = 24`). No cloud inference server is required.
- **True Loopback HTTP API Decoupling:** Rather than wiring patient UI directly to mock in-memory Dart timers, the Local Virtual CGM Device runs as a standalone `dart:io` `HttpServer` bound exclusively to `127.0.0.1` (`lib/virtual_device/virtual_cgm_server.dart`) enforcing `X-API-Key` authentication. Both external CGM APIs and the local Virtual CGM Device communicate through the exact same decoupled REST client (`lib/repositories/http_cgm_api_client.dart`), which never imports `virtual_cgm_server.dart`.
- **Locked Clinical Parameters & Zero Developer Clutter:** Patient-facing views (`SetupFlowScreen`, `MonitorScreen`, `HistoryScreen`, `SettingsScreen`) contain zero weight editors, zero `ISF` sliders, zero raw probability dumps, and zero mode cross-contamination. Raw model diagnostics and virtual HTTP stress triggers are isolated inside a hidden `DevDiagnosticsSheet` unlocked by tapping `Version 1.0.0` five times in Settings.
- **Deterministic Clinical Override:** Deterministic active thresholds (`< 70.0 mg/dL` -> `Low Glucose Now`, `> 180.0 mg/dL` -> `High Glucose Now`) always override probabilistic forecasts, and status evaluation lives in one single place (`AppController.evaluateClinicalStatus`) shared identically by Monitor and History.

---

## 2. End-to-End System Workflow

```text
+------------------------------------------------------------------------------+
| 1. SETUP & INGESTION (TrackingMode - Strictly Isolated Workspace)            |
|   [apiExternal]       HttpCgmApiClient -> External CGM REST Contract       |
|                       (/v1/* + X-API-Key, or Nightscout/Dexcom adapter)      |
|   [apiVirtualDevice]  HttpCgmApiClient -> http://127.0.0.1 (VirtualCgmServer)|
|                       (Synthetic 60d / 17,280-tick test feed + 5s FF mode)   |
|   [manual]            Direct 5-min check-in + silent 11-reading FIR primer   |
+--------------------------------------+---------------------------------------+
                                       | CGMTick (Isolate.run JSON decode for 60d sync)
                                       v
+------------------------------------------------------------------------------+
| 2. ON-DEVICE BASELINE & CALIBRATION (lib/calibration/baseline_calibrator.dart)|
|   - General Adult Baseline: cgmMean=140, cgmStd=45, basal proxy, locked 0.55 |
|   - 60-Day History Sync: computes true multi-month mean/std + bounded 1D     |
|     ISF candidate search over up to 120 windows with F1 Dual-Guardrail (-5%) |
+--------------------------------------+---------------------------------------+
                                       | PatientBaseline (Immutable / Read-Only)
                                       v
+------------------------------------------------------------------------------+
| 3. DART DSP PIPELINE (lib/dsp/signal_processor.dart)                         |
|   - Bounded 48-tick ring buffer (O(1) push/evict; linear pass FIR/EMA)       |
|   - Warm-Up Guardrail: blocks ML prediction until bufferCount >= 11          |
|   - Velocity: (cgm[t] - cgm[t-1]) / 5.0  mg/dL/min                           |
|   - Savitzky-Golay FIR Filter (window = 11, polyorder = 2, edge-clamped)     |
|   - Recursive Pharmacokinetic EMA: IOB (halflife=12), COB (halflife=18)      |
|   - Long-Term Baseline Standardization (anti-skew cohort stats), clip [-5, 5]|
|   - Slice last PAST_STEPS = 6 -> temporal [1, 6, 3] + static [1, 5] float32  |
+--------------------------------------+---------------------------------------+
                                       | Float32List(18), Float32List(5)
                                       v
+------------------------------------------------------------------------------+
| 4. ON-DEVICE ONNX INFERENCE ENGINE (lib/inference/onnx_inference_engine.dart)|
|   - Executes assets/cgm_model.onnx (499,801 bytes, opset 15, 117,766 FP32 wts)|
|   - Explicit OrtValue native tensor disposal inside finally block            |
|   - Outputs raw softmax probabilities: [P(Normal), P(Hypo), P(Hyper)]        |
+--------------------------------------+---------------------------------------+
                                       |
                                       v
+------------------------------------------------------------------------------+
| 5. TWO-LAYER CLINICAL SAFETY & SINGLE STATUS SOURCE (app_controller.dart)    |
|   Layer 1 (Deterministic Active Override - Never Overruled by ML):           |
|     - currentCgm < 70.0   --> Low Glucose Now  (ClinicalStatus.lowNow)       |
|     - currentCgm > 180.0  --> High Glucose Now (ClinicalStatus.highNow)      |
|   Layer 2 (30-Min Predictive Thresholding - No argmax):                      |
|     - probHypo  >= 0.55   --> Low Risk in 30m  (overrides High Risk on tie)  |
|     - probHyper >= 0.55   --> High Risk in 30m                               |
|     - Else                --> In Range                                       |
+--------------------------------------+---------------------------------------+
                                       | ForecastResult + HistoryEntry
                                       v
+------------------------------------------------------------------------------+
| 6. PATIENT WORKSPACE (lib/ui/screens/)                                       |
|   SetupFlowScreen -> HomeShell (Monitor + History tabs) -> SettingsScreen    |
|   (Hidden DevDiagnosticsSheet unlocked via 5 taps on Version 1.0.0)          |
+------------------------------------------------------------------------------+
```

### 2.1 Loopback Virtual CGM HTTP Server (`lib/virtual_device/virtual_cgm_server.dart`)
- **Pre-Loaded Synthetic 2-Month Test Dataset:** On `start()`, deterministically synthesizes **60 days (`17,280` 5-minute readings)** featuring circadian excursions, 3 daily meals with insulin boluses, occasional post-meal hyperglycemia (`> 185 mg/dL`), and nocturnal/post-bolus dips (`< 72 mg/dL`), clamped to `[45.0, 340.0] mg/dL`. These readings are synthetic physiological test data used to exercise the sync and calibration pipeline—true personal calibration requires real patient history from an external endpoint implementing the GlucoHorizon REST contract (`/v1/health`, `/v1/history`, `/v1/latest`, `/v1/events` with `X-API-Key`, or an adapter bridge for Nightscout/Dexcom Share).
- **Strict `X-API-Key` Auth:** Binds exclusively to `InternetAddress.loopbackIPv4` (`127.0.0.1:8787`, falling back to ephemeral port `0` if busy) and enforces header `X-API-Key` across all routes (`HTTP 401` on missing/invalid key):
  - `GET /v1/health` — Device ID, sampling interval, `pace_seconds` (`300` or `5`), preloaded days (`60`), and total reading count.
  - `GET /v1/history?days=60` — Streams trailing 1–60 days of compact 5-minute `timestamp_ms`, `cgm`, `bolus`, `carbs`, and `basal` JSON records (`HttpCgmApiClient` decodes the payload off the UI thread on the client side via `Isolate.run`).
  - `GET /v1/latest` — Returns the latest 5-minute reading.
  - `POST /v1/events` — Accepts `{ "carbs", "bolus" }` to drive simplified insulin/carb momentum kinetics over subsequent readings.
  - `POST /v1/control` — Supports `set_pace` (`300s` Live vs. `5s` Fast-Forward), `step` (+5 simulated minutes), `induce_hypo`, `induce_hyper`, and `reset_normal`.
- **Android Network Security (`network_security_config.xml`):** Globally enforces `cleartextTrafficPermitted="false"` (HTTPS required for external servers) while allowing cleartext strictly for `127.0.0.1` and `localhost`.

### 2.2 On-Device DSP Pipeline (`lib/dsp/signal_processor.dart`)
Every `CGMTick` passes sequentially through:

- **Ring Buffer & Warm-Up Guardrail:** Bounded-memory 48-tick ring buffer (4 hours at 5-minute steps) with `O(1)` insertion/eviction and a linear pass over the active window (`<= 48` items) for FIR smoothing and EMA calculation. Neural inference executes once `bufferCount >= 11`.
- **Rate-of-Change Velocity:**

$$
\text{velocity}_t = \frac{\text{cgm}_t - \text{cgm}_{t-1}}{5.0} \quad (\text{mg/dL/min})
$$

- **Savitzky-Golay FIR Smoothing (`window = 11`, `polyorder = 2`):**
  1D symmetric convolution with clamped edge padding (`sampleIndex = (i + k).clamp(0, n - 1)`) using exact SciPy coefficients:

```text
[-0.08391608, 0.02097902, 0.10256410, 0.16083916, 0.19580420,
  0.20745921, 0.19580420, 0.16083916, 0.10256410, 0.02097902, -0.08391608]
```

- **Pharmacokinetic EMA (`computeEma`):** Recursive filter matching `pandas.Series.ewm(halflife=h, adjust=False).mean()`:

$$
\text{EMA}_t = x_t \alpha + \text{EMA}_{t-1}(1 - \alpha), \qquad \alpha = 1 - \exp\left(\frac{\ln(0.5)}{h}\right)
$$

  - **Insulin on Board (`IOB`):** `halflife = 12` ticks (60 minutes)
  - **Carbs on Board (`COB`):** `halflife = 18` ticks (90 minutes)
  - *Note:* If offline training used Pandas' default `adjust=True`, early-window EMA values differ slightly during initial warm-up ticks before converging to the steady-state decay.
- **Long-Term Baseline Standardization (Anti-Skew Fix):**
  Standardizing against a short 48-tick rolling buffer causes **4-hour plateau washout**: a patient sustained at `230 mg/dL` for 4 hours has rolling `mean = 230.0`, collapsing the normalized CGM feature to `0.0` (indistinguishable from euglycemia). Using synced 60-day baseline statistics or locked cohort constants preserves true signal (`(230 - 140) / 45 = +2.0`; `(65 - 140) / 45 = -1.667`):

| Feature | General Cohort Mean | General Cohort Std | Std Floor | Clip Bounds |
| :--- | :---: | :---: | :---: | :---: |
| `CGM_smooth` (mg/dL) | `140.0` | `45.0` | `>= 5.0` | `[-5.0, 5.0]` |
| `IOB` (U eq.) | `0.08` | `0.20` | `>= 0.1` | `[-5.0, 5.0]` |
| `COB` (g eq.) | `1.20` | `3.50` | `>= 1.0` | `[-5.0, 5.0]` |

The trailing `PAST_STEPS = 6` standardized steps (30-minute window) are flattened row-major into `Float32List(18)`.

---

## 3. Neural Network Architecture & Calibration Math

The upstream Keras model (`models_archive/cgm_3way_gru_film_global_5var.keras`, `698,040` bytes) is exported as an FP32 ONNX graph to `assets/cgm_model.onnx` (`499,801` bytes, ONNX opset `15`, **`117,766` FP32 weights** plus `15` `INT64`/`INT32` graph shape constants).

```text
  final_temporal_input [1, 6, 3]             final_static_input [1, 5]
  (6 x [CGM_smooth, IOB, COB])               ([Age_n, BMI_n, ISF_latent, sin_t, cos_t])
               |                                          |
               v                                          v
  +-------------------------+                +--------------------------+
  |   Frozen GRU Encoder    |                | FiLM Conditioning Branch |
  |   [1, 6, 3] -> [1, 128] |                | Dense -> gamma, beta     |
  +------------+------------+                +------------+-------------+
               | h [1, 128]                               | gamma [1, 128], beta [1, 128]
               +--------------------+---------------------+
                                    |
                                    v
                       h_mod = (h * gamma) + beta
                                    |
                                    v
                       +-------------------------+
                       |   Dense + Softmax Head  |
                       +------------+------------+
                                    |
                                    v
                       functional_1 [1, 3]
                  [P(Normal), P(Hypo), P(Hyper)]
```

### Input & Output Tensor Specifications
1. **`final_temporal_input` (`float32`, shape `[batch, 6, 3]`):**
   Last 6 normalized 5-minute steps of `[CGM_smooth, IOB, COB]`.
2. **`final_static_input` (`float32`, shape `[batch, 5]`):**
   `[Age_norm, BMI_norm, ISF_latent, sin(2*pi*hour/24), cos(2*pi*hour/24)]` where:
   - `Age_norm = clip((age - 40.0) / 15.0, -3.0, 3.0)`
   - `BMI_norm = clip((bmi - 25.0) / 5.0, -3.0, 3.0)`
   - `ISF_latent`: initialized from `basal` proxy `clip((basal_median - 1.0) / 1.0, -3.0, 3.0)` or selected via F1-guardrailed 60-day history calibration (`BaselineCalibrator`).
3. **Output (`functional_1`, `float32`, shape `[batch, 3]`):**
   Prediction horizon is `FUTURE_STEPS = 6` (next 30 minutes). Target definitions:
   - **Hypo:** `min(future_CGM) < 75 mg/dL` (providing an intentional `5 mg/dL` early-warning buffer above the deterministic Layer 1 `70.0 mg/dL` active hypoglycemia cutoff).
   - **Hyper:** `min(future_CGM) >= 75 mg/dL` and `max(future_CGM) > 180 mg/dL`
   - **Normal:** Otherwise.

### Calibration Strategy (Offline Python `PatientCalibrationWrapper` & On-Device `BaselineCalibrator`)
- **Offline Python Onboarding (`PatientCalibrationWrapper`):** Freezes all `117,766` FP32 global weights and trains only a single scalar (`learned_isf`) via backpropagation (onboarding 20% split, Adam `lr = 0.01`, `EarlyStopping(patience = 2)`) with Dual-Event Trigger (`Hypo + Hyper >= 50`), F1 Dual-Guardrail Rollback (`> 0.05` F1 drop), and `precision_recall_curve` threshold tuning (`min_precision = 0.60`).
- **On-Device Sync (`BaselineCalibrator`):** Runs `calibrateFromHistory` on synced 60-day `/v1/history` payloads, extracting multi-month statistics and evaluating 7 candidate `ISF` scalars across up to 120 chronological windows with the exact same F1 Dual-Guardrail rollback protection (`> 0.05` drop rejected). In Manual mode, `buildNeutralPrimerTicks` silently primes the 11-point FIR window so forecasting starts immediately on the first user check-in.

---

## 4. Empirical Holdout Evaluation

> **Benchmark Scope Note:** The offline Python training, full backpropagation calibration (`PatientCalibrationWrapper`), and `IOBP2` holdout evaluation notebooks/scripts are maintained outside this Android inference repository. This repository ships the exported `assets/cgm_model.onnx` artifact (plus archived `.keras` files under `models_archive/`) and the mobile DSP, HTTP client, calibration guardrail, and UI verification suites.

Evaluated chronologically (first 20% onboarding calibration / final 80% unseen future evaluation) across **13 unseen `IOBP2` holdout patients (`187,965` valid 5-minute windows)** from the MetaBoNet CGM 2025 dataset (20.2M training windows processed via a chunked `float16` pipeline, reducing peak preprocessing RAM from `10.3 GB` to `5.1 GB`).

### Cohort-Wide Summary (13 Unseen Holdout Patients)
| Metric | Phase A: Zero-Shot Proxy (`argmax`) | Phase C: Calibrated ISF + Tuned Thresholds | Mean Delta |
| :--- | :---: | :---: | :---: |
| **Hypo Precision (Mean)** | 66.0% | **72.5%** | **+6.5%** |
| **Hypo Recall (Mean)** | 78.9% | **74.1%** | -4.8% |
| **Hypo F1 (Mean)** | 0.676 | **0.698** | **+0.022** |
| **Hyper Precision (Mean)** | 87.6% | **93.1%** | **+5.5%** |
| **Hyper Recall (Mean)** | 90.9% | **91.1%** | **+0.2%** |
| **Hyper F1 (Mean)** | 0.885 | **0.920** | **+0.035** |

### Key Patient-Level Case Studies (Outlier Rescues, Rollbacks & Known Edge Cases)
| Patient ID | Windows | Phase A Hypo (P / R / F1) | Phase C Hypo (P / R / F1) | Phase A -> C Hyper F1 | Engineering Takeaway |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `IOBP2-128` | 16,429 | 38.5% / 92.6% / 0.544 | **63.1% / 83.5% / 0.719** | 0.828 -> **0.901** | Rollback held ISF (`-0.950`); `0.77/0.81` thresholds lifted Hypo F1 **+0.175** |
| `IOBP2-302` | 23,150 | 43.5% / 93.0% / 0.593 | **83.0% / 62.8% / 0.715** | 0.886 -> **0.976** | Dual ISF (`-0.892 -> -0.655`) + thresholds: Hypo Precision nearly doubled (+39.5%) |
| `IOBP2-492` | 17,156 | 94.9% / 25.9% / 0.407 | **37.6% / 91.4% / 0.533** | 0.925 -> **0.937** | Outlier rescue: ISF shift (`-0.948 -> -1.184`) lifted Recall 25.9% -> 91.4% (+0.126 F1) |
| `IOBP2-539` | 23,088 | 45.8% / 89.6% / 0.606 | **75.4% / 62.4% / 0.683** | 0.868 -> **0.903** | Cut false hypo alarms sharply (+29.6% precision, +0.077 F1) |
| `IOBP2-222` | 7,239 | 82.3% / 86.7% / 0.844 | **96.6% / 64.9% / 0.776** | 0.815 -> **0.943** | Rollback prevented an unguarded -36.4% hypo recall collapse; Hyper F1 surged +0.128 |
| `IOBP2-3` | 7,313 | 80.7% / 71.2% / 0.756 | 53.3% / 90.6% / 0.671 | 0.908 -> **0.917** | Known edge case: aggressive `0.21` val threshold overfit onboarding split (-0.085 Hypo F1) |

---

## 5. Repository Structure, Build & Verification

### Directory Tree
```text
assets/
  cgm_model.onnx                           # FP32 ONNX export of FiLM-GRU (117,766 weights; 499,801 bytes, opset 15)
models_archive/
  cgm_3way_gru_film_global_5var.keras      # Upstream trained Keras model archive (698,040 bytes)
lib/
  main.dart                                # App bootstrap routing between SetupFlowScreen and HomeShell
  calibration/
    baseline_calibrator.dart               # General Adult Baseline, neutral FIR primer & F1-guardrailed 60-day sync
  dsp/
    signal_processor.dart                  # 48-tick ring buffer, Savgol FIR, IOB/COB EMA, baseline scaling
  inference/
    inference_engine.dart                  # Abstract InferenceEngine contract (FFI/ORT swappable)
    onnx_inference_engine.dart             # ONNX Runtime session & explicit OrtValue memory disposal
  models/
    cgm_tick.dart                          # Immutable 5-minute CGM + bolus/carbs/basal record + JSON codec
    patient_baseline.dart                  # Immutable read-only PatientBaseline parameters
    forecast_state.dart                    # ClinicalStatus, ForecastResult & HistoryEntry
  repositories/
    http_cgm_api_client.dart               # Decoupled dart:io REST client with X-API-Key & Isolate.run JSON parser
  state/
    app_controller.dart                    # Central ChangeNotifier, mode isolation, polling & safety classifier
  ui/
    theme/
      app_theme.dart                       # Dark clinical palette tokens
    screens/
      setup_flow_screen.dart               # 2-step onboarding (External API, Virtual CGM, Manual)
      home_shell.dart                      # 2-tab workspace (Monitor, History) + Settings launcher
      monitor_screen.dart                  # Mode-isolated Monitor view + Virtual Fast-Forward 5s bar
      history_screen.dart                  # Clean single-source-of-truth patient glucose log
      settings_screen.dart                 # Connection summary, masked API key, 5-tap secret trigger
    widgets/
      dev_diagnostics_sheet.dart           # Hidden Developer Diagnostics & virtual HTTP stress triggers
  virtual_device/
    virtual_cgm_server.dart                # Loopback 127.0.0.1 HTTP server pre-loaded with 60-day (17,280) data
test/
  virtual_cgm_server_test.dart             # X-API-Key 401 auth, 17,280-tick 60d preload, 5s pace & scenario HTTP tests
  http_cgm_client_test.dart                # REST lifecycle, Isolate.run parsing, 401/dead-port failure honesty
  dsp_and_calibration_test.dart            # Savgol parity, EMA adjust=False, sustained skew, 60d calibration rollback
  controller_safety_test.dart              # Layer 1 overrides, non-argmax thresholds, 5s Fast-Forward HTTP polling
  production_ui_widget_test.dart           # 360x780 & 412x915 responsive UI, zero leaks, 5-tap diagnostics tests
tool/
  audit_project.dart                       # Automated compliance, API decoupling, UI leak & ProGuard verifier
```

### Toolchain & Build Configuration
- **Flutter SDK:** `3.35.3` (`stable`) | **Dart SDK:** `3.9.2`
- **Core Packages (`pubspec.yaml`):** `flutter_onnxruntime: ^1.9.0`, `fl_chart: ^1.3.1`, `shared_preferences: ^2.5.5`, `intl: ^0.20.3`
- **Android Native Config (`android/app/build.gradle.kts`, `proguard-rules.pro`, `network_security_config.xml`):**
  - `minSdk = 24`, Java/Kotlin compatibility `11`, `INTERNET` permission enabled
  - Global HTTPS enforcement with cleartext permitted strictly for `127.0.0.1` and `localhost`
  - Release ProGuard keep rule: `-keep class ai.onnxruntime.** { *; }`

### Local Verification & APK Build Commands

```bash
# 1. Fetch Dart/Flutter dependencies
flutter pub get

# 2. Run automated architecture, API decoupling & patient-UI leak auditor
dart run tool/audit_project.dart

# 3. Run static analysis
flutter analyze

# 4. Run full server, HTTP client, DSP/calibration, safety, and UI test suite
flutter test --reporter expanded

# 5. Build release Android APK (bundles assets/cgm_model.onnx)
flutter build apk --release
```

### Known Limitations & Engineering Roadmap
- **One-Shot Onboarding Drift:** Single-pass onboarding calibration can drift over multi-month insulin sensitivity shifts (e.g., illness, seasonality, exercise regime changes). Planned mitigation: rolling 14-day background recalibration with dual-guardrail validation.
- **Training Cohort Standardization Alignment:** The global v1 model was trained on per-patient multi-week standardization statistics while the mobile runtime enforces synced long-term or fixed cohort baseline constants to eliminate 4-hour plateau washout. Training v2 directly against fixed global physiological constants will remove residual distribution mismatch.
- **Native C++ Dart FFI Engine:** Future engine upgrade replacing `flutter_onnxruntime` method-channel overhead with a zero-heap, 64-byte aligned arena allocator and ARM64 NEON SIMD-vectorized GRU/FiLM kernels behind the existing `InferenceEngine` interface.

---

## 6. Dataset, Attribution & Disclaimer

- **Dataset:** **MetaBoNet CGM Public 2025** (`metabonet-cgm-public-2025` / `metabonet_public_2025.parquet` on Kaggle), utilizing the clinical CGM, insulin bolus, basal rate, carbohydrate intake, and demographic columns (`CGM`, `bolus`, `basal`, `carbs`, `age`, `weight`, `height`, `is_test`), with chronological holdout benchmarking conducted on unseen `IOBP2` cohort subjects.
- **Medical Disclaimer:** This repository is an offline Android mobile ML research prototype. It is **not** FDA- or CE-cleared medical device software and must **not** be used for clinical diagnosis, treatment decisions, or autonomous insulin dosing.
