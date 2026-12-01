# NeuroCGM

An offline, on-device Android Continuous Glucose Monitoring (CGM) 30-minute metabolic risk forecasting platform built in Flutter (Dart) and executed locally via **ONNX Runtime (`flutter_onnxruntime`)**.

NeuroCGM runs a Feature-wise Linearly Modulated (**FiLM**) Gated Recurrent Unit (**GRU**) neural network entirely on edge hardware with zero cloud dependency. It personalizes a frozen global temporal backbone to an individual patient's insulin sensitivity through **1-scalar backpropagation (`Learned_ISF`)**, protected by an **F1-based Dual-Guardrail rollback** and **Precision-Recall curve threshold tuning** to suppress alarm fatigue without sacrificing severe hypoglycemia sensitivity.

---

## 1. Architecture Thesis & Edge Guarantees

- **100% Offline Inference:** Signal smoothing, pharmacokinetic modeling, feature scaling, neural forward passes (`assets/cgm_model.onnx`), and clinical safety overrides execute strictly in-process on Android (`minSdk = 24`). No FastAPI backend, cloud inference server, or external network calls are required.
- **Frozen Backbone, 1-Scalar Adaptation:** Retraining recurrent networks on mobile hardware risks overfitting small patient histories and catastrophic forgetting. NeuroCGM freezes all 150k+ global GRU and dense weights and calibrates only a single latent insulin sensitivity factor (`learned_isf`) plus per-patient probability decision boundaries during onboarding.
- **Deterministic Clinical Override:** Neural classifiers are never trusted unconditionally over active physiological telemetry. Deterministic safety bounds (`< 70.0 mg/dL` and `> 180.0 mg/dL`) always override probabilistic outputs, and active/predictive statuses are computed in one single place (`CgmController`) across all UI views.

---

## 2. End-to-End System Workflow

```text
+------------------------------------------------------------------------------+
| 1. DATA INGESTION (DataSourceMode - Strictly Isolated, Timer & Buffer Reset) |
|   [inbuiltSimulator]  DummyCgmService (300s Battery / 5s Demo / Scenario Lab)|
|   [manualInput]       Direct 5-min entry (cgm, carbs, bolus, basal + Seeder) |
|   [deviceApi]         BleCgmService (0x181F / 0xFEBC GATT, 0 fake ticks)     |
+--------------------------------------+---------------------------------------+
                                       | CGMTick (5-min interval)
                                       v
+------------------------------------------------------------------------------+
| 2. DART DSP PIPELINE (lib/dsp/signal_processor.dart)                         |
|   - O(1) Ring Buffer (capacity = 48 ticks / 4 hrs); Warm-Up Guardrail (< 11) |
|   - Velocity: (cgm[t] - cgm[t-1]) / 5.0  mg/dL/min                           |
|   - Savitzky-Golay FIR Filter (window = 11, polyorder = 2, edge-clamped)     |
|   - Recursive Pharmacokinetic EMA: IOB (halflife=12), COB (halflife=18)      |
|   - Long-Term Baseline Standardization (anti-skew cohort stats), clip [-5, 5]|
|   - Slice last PAST_STEPS = 6 -> temporal [1, 6, 3] + static [1, 5] float32  |
+--------------------------------------+---------------------------------------+
                                       | Float32List(18), Float32List(5)
                                       v
+------------------------------------------------------------------------------+
| 3. ONNX EDGE INFERENCE ENGINE (lib/inference/onnx_inference_engine.dart)     |
|   - Executes assets/cgm_model.onnx (499,801 bytes, opset 15)                 |
|   - Explicit OrtValue native tensor disposal inside finally block            |
|   - Outputs raw softmax probabilities: [P(Normal), P(Hypo), P(Hyper)]        |
+--------------------------------------+---------------------------------------+
                                       |
                                       v
+------------------------------------------------------------------------------+
| 4. TWO-LAYER CLINICAL SAFETY & SINGLE STATUS SOURCE (cgm_controller.dart)    |
|   Layer 1 (Deterministic Active Override - Never Overruled by ML):           |
|     - currentCgm < 70.0   --> ACTIVE HYPO                                    |
|     - currentCgm > 180.0  --> ACTIVE HYPER                                   |
|   Layer 2 (30-Min Predictive Thresholding - No argmax):                      |
|     - bufferCount < 11              --> WARMING UP                           |
|     - probHypo  >= hypoThreshold    --> HYPO RISK   (overrides Hyper on tie) |
|     - probHyper >= hyperThreshold   --> HYPER RISK                           |
|     - Else                          --> NORMAL                               |
+--------------------------------------+---------------------------------------+
                                       | PredictionResult + TickLogEntry
                                       v
+------------------------------------------------------------------------------+
| 5. CYBER-MEDICAL 3-TAB UI (lib/ui/dashboard_screen.dart)                     |
|   Tab 0: Monitor (Hero card, active thresholds, 48-tick chart, IOB/COB bars) |
|   Tab 1: Log (Adaptive manual tick / meal+bolus overlay, shared-status log)  |
|   Tab 2: Source & Setup (Mode switch, Scenario Lab, BLE info, FiLM tuning)   |
+------------------------------------------------------------------------------+
```

### 2.1 Strictly Isolated Ingestion Modes (`DataSourceMode`)
Defined in `lib/repositories/cgm_repository.dart` and orchestrated by `CgmController` (`lib/state/cgm_controller.dart`). Switching modes immediately cancels prior timers and stream subscriptions, clears the 48-tick ring buffer, clears the log history, and wipes any pending intake queue so streams never contaminate each other:

1. **Inbuilt CGM Simulator (`inbuiltSimulator` -> `DummyCgmService`):**
   - Two-compartment physiological mock with resting drift toward `105–125 mg/dL` and physical bounds `[40.0, 350.0] mg/dL`.
   - Supports `PollingMode.edgeBattery` (300s / 5-min real-time pace), `PollingMode.demo5Sec` (5s accelerated replay), manual `Step Now`, queued carb/bolus injection, and an interactive Risk Scenario Lab (`normalBaseline`, `induceHypoCrash` via `5.5U` insulin bolus, `induceHyperSpike` via `80.0g` unbolused meal).
2. **Pure Manual 5-Min Input (`manualInput`):**
   - Stops all periodic timers. Users explicitly enter validated readings (`cgm` in `[40, 400]`, `carbs` in `[0, 300]`, `bolus` in `[0, 30]`, `basal` in `[0, 10]`).
   - Includes a 1-tap `Seed 11 Normal Ticks (110 mg/dL)` helper to prime the Savitzky-Golay FIR window immediately for manual stress testing.
3. **CGM Device API (`deviceApi` -> `BleCgmService`):**
   - Targets Bluetooth SIG CGM GATT (`0000181F-0000-1000-8000-00805F9B34FB`), Dexcom proprietary UUID (`0000FEBC-0000-1000-8000-00805F9B34FB`), and Measurement Characteristic `00002AA7` (IEEE-11073 16-bit SFLOAT decoder) alongside Android Health Connect readiness.
   - Enforces a strict **Zero Fake Data Rule**: emits `0` synthetic ticks when disconnected (`SENSOR DISCONNECTED`) and merges queued manual carbs/bolus when live notifications arrive.

### 2.2 On-Device DSP Pipeline (`lib/dsp/signal_processor.dart`)
Every `CGMTick` passes sequentially through:
- **Ring Buffer & Warm-Up Guardrail:** `O(1)` eviction queue capped at `maxCapacity = 48` ticks (4 hours). ML inference is blocked while `bufferCount < 11` (`RiskStatus.warmingUp`).
- **Rate-of-Change Velocity:**
  $$\text{velocity}_t = \frac{\text{cgm}_t - \text{cgm}_{t-1}}{5.0} \quad (\text{mg/dL/min})$$
- **Savitzky-Golay FIR Smoothing (`window = 11`, `polyorder = 2`):**
  1D symmetric convolution with clamped edge padding (`sampleIndex = (i + k).clamp(0, n - 1)`) using exact SciPy coefficients:
  ```text
  [-0.08391608, 0.02097902, 0.10256410, 0.16083916, 0.19580420,
    0.20745921, 0.19580420, 0.16083916, 0.10256410, 0.02097902, -0.08391608]
  ```
- **Pharmacokinetic EMA (`computeEma`):** Exact recursive equivalent of `pandas.Series.ewm(halflife=h).mean()`:
  $$\text{EMA}_t = x_t \alpha + \text{EMA}_{t-1}(1 - \alpha), \qquad \alpha = 1 - \exp\!\left(\frac{\ln(0.5)}{h}\right)$$
  - **Insulin on Board (`IOB`):** `halflife = 12` ticks (60 minutes)
  - **Carbs on Board (`COB`):** `halflife = 18` ticks (90 minutes)
- **Long-Term Baseline Standardization (Anti-Skew Fix):**
  Standardizing against the 48-tick rolling buffer suffers from severe **4-hour plateau washout**: a patient sustained at `230 mg/dL` for 4 hours has rolling `mean = 230.0`, collapsing the normalized CGM feature fed to the GRU to `0.0` (indistinguishable from euglycemia). Replacing short-window statistics with training-cohort long-term baseline constants preserves absolute hyper/hypo signal (`(230 - 140) / 45 = +2.0`; `(65 - 140) / 45 = -1.667`):

  | Feature | Default Cohort Mean | Default Cohort Std | Std Floor | Clip Bounds |
  | :--- | :---: | :---: | :---: | :---: |
  | `CGM_smooth` (mg/dL) | `140.0` | `45.0` | `>= 5.0` | `[-5.0, 5.0]` |
  | `IOB` (U eq.) | `0.08` | `0.20` | `>= 0.1` | `[-5.0, 5.0]` |
  | `COB` (g eq.) | `1.20` | `3.50` | `>= 1.0` | `[-5.0, 5.0]` |

  The last `PAST_STEPS = 6` standardized steps (30-minute window) are flattened row-major into `Float32List(18)`.

### 2.3 Edge ONNX Inference & Safety Layer
- `OnnxInferenceEngine` (`lib/inference/onnx_inference_engine.dart`) implements `InferenceEngine` (`lib/inference/inference_engine.dart`), decoupling inference from UI and DSP so `flutter_onnxruntime` can later be swapped directly for a custom C++ Dart FFI engine.
- Every native `OrtValue` input and output buffer is disposed inside a `finally` block to prevent JNI/native heap leaks over multi-day monitoring sessions.
- Clinical status is computed once in `CgmController.evaluateClinicalStatus(...)` and stored inside both `PredictionResult` (Monitor Hero Card) and `TickLogEntry` (Log History rows). Thresholds default to **`0.55 / 0.55`** (`Balanced Default`) with a **`0.77 / 0.81`** (`Strict Outlier`) preset and `0.30..0.90` sliders persisted in `shared_preferences`.

---

## 3. Neural Network Architecture & Calibration Math

The Keras training model (`models_archive/cgm_3way_gru_film_global_5var.keras`, 698,040 bytes) is exported to `assets/cgm_model.onnx` (499,801 bytes, ONNX opset 15).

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

### Input Tensor Specifications
1. **`final_temporal_input` (`float32`, shape `[batch, 6, 3]`):**
   Last 6 normalized 5-minute steps of `[CGM_smooth, IOB, COB]`.
2. **`final_static_input` (`float32`, shape `[batch, 5]`):**
   `[Age_norm, BMI_norm, ISF_latent, sin(2*pi*hour/24), cos(2*pi*hour/24)]` where:
   - `Age_norm = clip((age - 40.0) / 15.0, -3.0, 3.0)`
   - `BMI_norm = clip((bmi - 25.0) / 5.0, -3.0, 3.0)`
   - `ISF_latent`: initialized zero-shot on Day 1 from the patient's basal proxy `clip((basal_median - 1.0) / 1.0, -3.0, 3.0)`, then updated with the calibrated scalar `learned_isf`.
3. **Output (`functional_1`, `float32`, shape `[batch, 3]`):**
   Horizon is `FUTURE_STEPS = 6` (next 30 minutes). Target definitions:
   - **Hypo:** `min(future_CGM) < 75 mg/dL`
   - **Hyper:** `min(future_CGM) >= 75 mg/dL` and `max(future_CGM) > 180 mg/dL`
   - **Normal:** Otherwise.

### 1-Scalar Latent Calibration (`PatientCalibrationWrapper`)
1. **Parameter Freezing:** All 150k+ global parameters in the GRU encoder, FiLM Dense generator, and Softmax head remain frozen. Only a single trainable scalar (`learned_isf`) spliced at index `2` of `final_static_input` is updated via backpropagation (onboarding 20% split: 80/20 train/val, Adam `lr = 0.01`, `EarlyStopping(patience = 2)`).
2. **Dual-Event Onboarding Trigger:** Calibration is skipped if combined `(Hypo + Hyper) < 50` windows exist in onboarding data, avoiding latent drift during normoglycemic "Silent Weeks".
3. **F1 Dual-Guardrail Rollback:** Calibration commits only if neither validation Hypo F1 nor validation Hyper F1 degrades by `> 0.05`. Otherwise, `learned_isf` automatically rolls back to the Day-1 basal proxy.
4. **PR-Curve Threshold Optimization:** Rather than `argmax`, validation probabilities are swept via `precision_recall_curve` to select patient-specific thresholds maximizing F1 under a `min_precision = 0.60` floor.

---

## 4. Empirical Holdout Evaluation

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
  cgm_model.onnx                           # Quantized/exported FiLM-GRU ONNX model (499,801 bytes, opset 15)
lib/
  main.dart                                # App bootstrap and dark cyber-medical theme entry point
  dsp/
    signal_processor.dart                  # 48-tick ring buffer, Savgol FIR, IOB/COB EMA, baseline scaling
  inference/
    inference_engine.dart                  # Abstract InferenceEngine contract (FFI/ORT swappable)
    onnx_inference_engine.dart             # ONNX Runtime session & explicit OrtValue memory disposal
  models/
    cgm_tick.dart                          # Immutable 5-minute CGM + bolus/carbs/basal record
    prediction_result.dart                 # RiskStatus, TickLogEntry, and PredictionResult models
  repositories/
    cgm_repository.dart                    # DataSourceMode, PollingMode, SimScenario, CGMRepository interface
    dummy_cgm_service.dart                 # Two-compartment pharmacokinetic microcontroller simulator
    ble_cgm_service.dart                   # BLE GATT 0x181F / 0xFEBC & IEEE-11073 SFLOAT decoder stub
  state/
    cgm_controller.dart                    # Central ChangeNotifier, threshold persistence & safety classifier
  ui/
    dashboard_screen.dart                  # 3-tab UI (Monitor, Log, Source & Setup) + fl_chart graphs
test/
  dsp_signal_processor_test.dart           # Warm-up, ring cap, Savgol parity, EMA, sustained-skew tests
  controller_and_simulator_test.dart       # Thresholds, deterministic overrides, mode isolation, single source
  dashboard_widget_test.dart               # Responsive layout (360x780 & 412x915) & live state UI tests
tool/
  audit_project.dart                       # Automated compliance, zero-fake-BLE & ProGuard verifier
  check_onnx_graph.py                      # Offline Python ONNX structural & forward-pass verifier
```

### Toolchain & Build Configuration
- **Flutter SDK:** `3.35.3` (`stable`) | **Dart SDK:** `3.9.2`
- **Core Packages (`pubspec.yaml`):** `flutter_onnxruntime: ^1.9.0`, `fl_chart: ^1.3.1`, `shared_preferences: ^2.5.5`, `intl: ^0.20.3`
- **Android Native Config (`android/app/build.gradle.kts` & `android/app/proguard-rules.pro`):**
  - `minSdk = 24`, Java/Kotlin compatibility `11`
  - Release ProGuard keep rule: `-keep class ai.onnxruntime.** { *; }`

### Local Verification & APK Build Commands
```bash
# 1. Fetch Dart/Flutter dependencies
flutter pub get

# 2. Run automated architecture & ProGuard compliance auditor
dart run tool/audit_project.dart

# 3. Run static analysis
flutter analyze

# 4. Run full DSP, controller, and responsive UI test suite (26 tests)
flutter test --reporter expanded

# 5. Optional: Inspect & verify assets/cgm_model.onnx graph with Python onnxruntime
python tool/check_onnx_graph.py

# 6. Build release Android APK (bundles assets/cgm_model.onnx)
flutter build apk --release
```

### Known Limitations & Engineering Roadmap
- **One-Shot Onboarding Drift:** Single-pass onboarding calibration can drift over multi-month insulin sensitivity shifts (e.g., illness, seasonality, exercise regime changes). Planned mitigation: rolling 14-day background recalibration with dual-guardrail validation.
- **Training Cohort Standardization Alignment:** The global v1 model was trained on per-patient multi-week standardization statistics while the edge runtime enforces fixed cohort baseline constants to eliminate 4-hour plateau washout. Training v2 directly against fixed global physiological constants will remove residual distribution mismatch.
- **Native C++ Dart FFI Engine:** Future engine upgrade replacing `flutter_onnxruntime` method-channel overhead with a zero-heap, 64-byte aligned arena allocator and SIMD-vectorized GRU/FiLM kernels behind the existing `InferenceEngine` interface.

---

## 6. Dataset, Attribution & Disclaimer

- **Dataset:** **MetaBoNet CGM Public 2025** (`metabonet-cgm-public-2025` / `metabonet_public_2025.parquet` on Kaggle), utilizing the clinical CGM, insulin bolus, basal rate, carbohydrate intake, and demographic columns (`CGM`, `bolus`, `basal`, `carbs`, `age`, `weight`, `height`, `is_test`), with chronological holdout benchmarking conducted on unseen `IOBP2` cohort subjects.
- **Medical Disclaimer:** This repository is an edge machine learning systems research prototype. It is **not** FDA- or CE-cleared medical device software and must **not** be used for clinical diagnosis, treatment decisions, or autonomous insulin dosing.
