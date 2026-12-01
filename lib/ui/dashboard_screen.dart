import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/prediction_result.dart';
import '../repositories/cgm_repository.dart';
import '../state/cgm_controller.dart';

/// Cyber-medical UI color palette constants.
class CyberTheme {
  static const Color background = Color(0xFF0B1120);
  static const Color card = Color(0xFF111827);
  static const Color cardBorder = Color(0xFF1E293B);
  static const Color primaryCyan = Color(0xFF0EA5E9);
  static const Color cyanAccent = Color(0xFF38BDF8);
  static const Color normalGreen = Color(0xFF10B981);
  static const Color hypoRed = Color(0xFFF43F5E);
  static const Color hyperAmber = Color(0xFFF59E0B);
  static const Color warmingCyan = Color(0xFF06B6D4);
  static const Color manualViolet = Color(0xFFA855F7);
  static const Color textMuted = Color(0xFF94A3B8);
  static const Color textWhite = Color(0xFFFFFFFF);

  static Color statusColor(RiskStatus status) {
    switch (status) {
      case RiskStatus.normal:
        return normalGreen;
      case RiskStatus.hypoRisk:
      case RiskStatus.activeHypo:
        return hypoRed;
      case RiskStatus.hyperRisk:
      case RiskStatus.activeHyper:
        return hyperAmber;
      case RiskStatus.warmingUp:
        return warmingCyan;
      case RiskStatus.disconnected:
        return hyperAmber;
    }
  }

  static String statusTitle(RiskStatus status) => status.displayTitle;

  static String statusSubtitle(RiskStatus status) => status.subtitle;
}

/// Production Cyber-Medical CGM Edge Forecasting Dashboard.
/// Features a strict 3-mode data architecture across 3 dedicated dark tabs:
/// Tab 0: Monitor (Live Dashboard)
/// Tab 1: Log (Separate 5-Min Manual Input)
/// Tab 2: Source & Setup (Data Ingestion & Physiological Scenarios)
class DashboardScreen extends StatefulWidget {
  final CgmController controller;

  const DashboardScreen({super.key, required this.controller});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _currentTabIndex = 0;

  // Controllers for Tab 2 (Log)
  final TextEditingController _manualCgmCtrl = TextEditingController(text: '110.0');
  final TextEditingController _manualCarbsCtrl = TextEditingController(text: '0');
  final TextEditingController _manualBolusCtrl = TextEditingController(text: '0.0');
  final TextEditingController _manualBasalCtrl = TextEditingController(text: '1.0');

  // Controllers for Overlay Intake in Simulator/BLE mode
  final TextEditingController _overlayCarbsCtrl = TextEditingController(text: '0');
  final TextEditingController _overlayBolusCtrl = TextEditingController(text: '0.0');

  // Controllers for Tab 3 (Profile Calibration)
  late TextEditingController _ageCtrl;
  late TextEditingController _bmiCtrl;
  late TextEditingController _isfCtrl;
  late TextEditingController _baseMeanCtrl;
  late TextEditingController _baseStdCtrl;

  @override
  void initState() {
    super.initState();
    _ageCtrl = TextEditingController(text: widget.controller.age.toStringAsFixed(0));
    _bmiCtrl = TextEditingController(text: widget.controller.bmi.toStringAsFixed(1));
    _isfCtrl = TextEditingController(text: widget.controller.calibratedIsf.toStringAsFixed(3));
    _baseMeanCtrl = TextEditingController(text: widget.controller.baselineCgmMean.toStringAsFixed(1));
    _baseStdCtrl = TextEditingController(text: widget.controller.baselineCgmStd.toStringAsFixed(1));
  }

  @override
  void dispose() {
    _manualCgmCtrl.dispose();
    _manualCarbsCtrl.dispose();
    _manualBolusCtrl.dispose();
    _manualBasalCtrl.dispose();
    _overlayCarbsCtrl.dispose();
    _overlayBolusCtrl.dispose();
    _ageCtrl.dispose();
    _bmiCtrl.dispose();
    _isfCtrl.dispose();
    _baseMeanCtrl.dispose();
    _baseStdCtrl.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    setState(() {
      _currentTabIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CyberTheme.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            Widget body;
            switch (_currentTabIndex) {
              case 0:
                body = _buildMonitorTab();
                break;
              case 1:
                body = _buildLogTab();
                break;
              case 2:
                body = _buildSourceTab();
                break;
              default:
                body = _buildMonitorTab();
            }

            return Column(
              children: [
                Expanded(child: body),
                _buildBottomNavigationBar(),
              ],
            );
          },
        ),
      ),
    );
  }

  // =========================================================================
  // CUSTOM SLEEK BOTTOM NAVIGATION BAR (NO WHITE SURFACES)
  // =========================================================================
  Widget _buildBottomNavigationBar() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        border: Border(
          top: BorderSide(color: CyberTheme.cardBorder, width: 1.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildNavTabItem(
            index: 0,
            icon: Icons.monitor_heart_rounded,
            label: 'Monitor',
            color: CyberTheme.cyanAccent,
          ),
          _buildNavTabItem(
            index: 1,
            icon: Icons.edit_note_rounded,
            label: 'Log',
            color: CyberTheme.manualViolet,
          ),
          _buildNavTabItem(
            index: 2,
            icon: Icons.tune_rounded,
            label: 'Source',
            color: CyberTheme.hyperAmber,
          ),
        ],
      ),
    );
  }

  Widget _buildNavTabItem({
    required int index,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final isSelected = _currentTabIndex == index;

    return GestureDetector(
      key: Key('nav_tab_$index'),
      onTap: () => _switchTab(index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(16.0),
          border: isSelected
              ? Border.all(color: color.withValues(alpha: 0.5), width: 1.0)
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 20.0,
              color: isSelected ? color : CyberTheme.textMuted,
            ),
            if (isSelected) ...[
              const SizedBox(width: 8.0),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w800,
                  fontSize: 12.0,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 1: MONITOR (LIVE DASHBOARD)
  // =========================================================================
  Widget _buildMonitorTab() {
    final controller = widget.controller;
    final result = controller.latestResult;
    final statusColor = CyberTheme.statusColor(result.status);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildActiveSourceBanner(),
          if (controller.pendingCarbs > 0 || controller.pendingBolus > 0) ...[
            const SizedBox(height: 10.0),
            _buildQueuedIntakePill(),
          ],
          const SizedBox(height: 14.0),
          _buildHeroPredictionCard(result, statusColor),
          const SizedBox(height: 16.0),
          _buildCgmTelemetryHistoryCard(),
          const SizedBox(height: 16.0),
          _buildPharmacokineticsCard(result),
          const SizedBox(height: 16.0),
        ],
      ),
    );
  }

  /// Top Active Source Banner: Unmistakable badge + mode-specific actions.
  Widget _buildActiveSourceBanner() {
    final controller = widget.controller;
    final mode = controller.dataSourceMode;

    switch (mode) {
      case DataSourceMode.inbuiltSimulator:
        final isBattery = controller.pollingMode == PollingMode.edgeBattery;
        return Container(
          padding: const EdgeInsets.all(12.0),
          decoration: BoxDecoration(
            color: CyberTheme.card,
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: CyberTheme.cyanAccent.withValues(alpha: 0.4), width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                      decoration: BoxDecoration(
                        color: CyberTheme.cyanAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8.0),
                        border: Border.all(color: CyberTheme.cyanAccent.withValues(alpha: 0.6), width: 1.0),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.memory_rounded, size: 14.0, color: CyberTheme.cyanAccent),
                          SizedBox(width: 5.0),
                          Flexible(
                            child: Text(
                              'INBUILT SIMULATOR',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: CyberTheme.cyanAccent,
                                fontSize: 11.0,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  // Step Now Button
                  OutlinedButton.icon(
                    key: const Key('step_now_button'),
                    onPressed: () => controller.stepNow(),
                    icon: const Icon(Icons.bolt_rounded, size: 14.0, color: CyberTheme.primaryCyan),
                    label: const Text(
                      'Step Now',
                      style: TextStyle(
                        color: CyberTheme.primaryCyan,
                        fontWeight: FontWeight.bold,
                        fontSize: 11.0,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: CyberTheme.primaryCyan, width: 1.0),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20.0)),
                      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
                      backgroundColor: CyberTheme.primaryCyan.withValues(alpha: 0.1),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8.0),
              // Segmented Toggle between 5-Min and 5-Sec Demo
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(20.0),
                  border: Border.all(color: const Color(0xFF334155), width: 1.0),
                ),
                padding: const EdgeInsets.all(2.0),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildModePill(
                        title: '5-Min (Edge Battery)',
                        isSelected: isBattery,
                        onTap: () => controller.setPollingMode(PollingMode.edgeBattery),
                      ),
                    ),
                    Expanded(
                      child: _buildModePill(
                        title: '5-Sec Demo',
                        isSelected: !isBattery,
                        onTap: () => controller.setPollingMode(PollingMode.demo5Sec),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case DataSourceMode.manualInput:
        return Container(
          padding: const EdgeInsets.all(12.0),
          decoration: BoxDecoration(
            color: CyberTheme.card,
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: CyberTheme.manualViolet.withValues(alpha: 0.4), width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                      decoration: BoxDecoration(
                        color: CyberTheme.manualViolet.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8.0),
                        border: Border.all(color: CyberTheme.manualViolet.withValues(alpha: 0.6), width: 1.0),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_note_rounded, size: 14.0, color: CyberTheme.manualViolet),
                          SizedBox(width: 5.0),
                          Flexible(
                            child: Text(
                              'MANUAL 5-MIN INPUT',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: CyberTheme.manualViolet,
                                fontSize: 11.0,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  const Text(
                    'Dormant',
                    style: TextStyle(color: CyberTheme.textMuted, fontSize: 11.0, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 8.0),
              ElevatedButton.icon(
                key: const Key('push_next_manual_button'),
                onPressed: () => _switchTab(1),
                icon: const Icon(Icons.arrow_forward_rounded, size: 14.0),
                label: const Text('Push Next 5-Min Reading ->', style: TextStyle(fontSize: 11.0, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: CyberTheme.manualViolet.withValues(alpha: 0.25),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
        );

      case DataSourceMode.deviceApi:
        final isConnected = controller.isBleConnected;
        final statusColor = isConnected ? CyberTheme.normalGreen : CyberTheme.hyperAmber;
        final statusLabel = controller.bleConnectionState == DeviceConnectionState.scanning
            ? 'SCANNING...'
            : (isConnected ? 'CONNECTED' : 'NO CGM SENSOR CONNECTED');

        return Container(
          padding: const EdgeInsets.all(12.0),
          decoration: BoxDecoration(
            color: CyberTheme.card,
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: statusColor.withValues(alpha: 0.4), width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8.0),
                        border: Border.all(color: statusColor.withValues(alpha: 0.6), width: 1.0),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bluetooth_searching_rounded, size: 14.0, color: statusColor),
                          const SizedBox(width: 5.0),
                          Flexible(
                            child: Text(
                              'DEVICE API • BLE',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  OutlinedButton.icon(
                    key: const Key('scan_ble_button'),
                    onPressed: () => controller.scanBleDevice(),
                    icon: Icon(Icons.refresh_rounded, size: 14.0, color: statusColor),
                    label: const Text(
                      'Scan BLE',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: statusColor,
                      side: BorderSide(color: statusColor.withValues(alpha: 0.6), width: 1.0),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6.0),
              Text(
                statusLabel,
                style: TextStyle(
                  color: statusColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildModePill({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 6.0),
        decoration: BoxDecoration(
          color: isSelected ? CyberTheme.primaryCyan : Colors.transparent,
          borderRadius: BorderRadius.circular(18.0),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: CyberTheme.primaryCyan.withValues(alpha: 0.4),
                    blurRadius: 8.0,
                    spreadRadius: 1.0,
                  )
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title,
            style: TextStyle(
              color: isSelected ? Colors.white : CyberTheme.textMuted,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              fontSize: 11.0,
            ),
          ),
        ),
      ),
    );
  }

  /// Queued Intake Pill: Shows staged dose waiting for the next 5-min tick.
  Widget _buildQueuedIntakePill() {
    final controller = widget.controller;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
      decoration: BoxDecoration(
        color: CyberTheme.hyperAmber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10.0),
        border: Border.all(color: CyberTheme.hyperAmber.withValues(alpha: 0.4), width: 1.0),
      ),
      child: Row(
        children: [
          const Icon(Icons.hourglass_top_rounded, size: 16.0, color: CyberTheme.hyperAmber),
          const SizedBox(width: 8.0),
          Expanded(
            child: Text(
              'Queued for next 5-min tick: +${controller.pendingCarbs.toStringAsFixed(0)}g Carbs • +${controller.pendingBolus.toStringAsFixed(1)}U Bolus',
              style: const TextStyle(
                color: CyberTheme.hyperAmber,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Hero Prediction Card: Neon status glow, 40px bold classification label,
  /// 3-column telemetry indicators, and probability distribution footer.
  Widget _buildHeroPredictionCard(PredictionResult result, Color statusColor) {
    final controller = widget.controller;
    final isDeviceDisconnected = controller.dataSourceMode == DataSourceMode.deviceApi &&
        !controller.isBleConnected &&
        controller.currentBuffer.isEmpty;

    final statusTitle = isDeviceDisconnected
        ? 'SENSOR DISCONNECTED'
        : CyberTheme.statusTitle(result.status);
    final statusSubtitle = isDeviceDisconnected
        ? 'No physical CGM transmitter connected via BLE or Health Connect.'
        : CyberTheme.statusSubtitle(result.status);

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: statusColor.withValues(alpha: 0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: statusColor.withValues(alpha: 0.22),
            blurRadius: 20.0,
            spreadRadius: 2.0,
          ),
        ],
      ),
      padding: const EdgeInsets.all(18.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Horizon pill badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
            decoration: BoxDecoration(
              color: CyberTheme.primaryCyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12.0),
              border: Border.all(color: CyberTheme.primaryCyan.withValues(alpha: 0.3), width: 1.0),
            ),
            child: const Text(
              'PREDICTION HORIZON: NEXT 30 MINUTES',
              style: TextStyle(
                color: CyberTheme.primaryCyan,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
              ),
            ),
          ),
          const SizedBox(height: 16.0),

          // Glowing Status Sphere & 40px bold label
          Row(
            children: [
              Container(
                width: 24.0,
                height: 24.0,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white,
                      statusColor,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: statusColor.withValues(alpha: 0.8),
                      blurRadius: 12.0,
                      spreadRadius: 2.0,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14.0),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    statusTitle,
                    style: TextStyle(
                      fontSize: 38.0,
                      fontWeight: FontWeight.w900,
                      color: statusColor,
                      letterSpacing: 1.5,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8.0),

          // Dynamic clinical subtitle
          Text(
            statusSubtitle,
            style: const TextStyle(
              color: CyberTheme.textMuted,
              fontSize: 13.0,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 18.0),
          Divider(color: CyberTheme.cardBorder, height: 1.0),
          const SizedBox(height: 16.0),

          // 3-Column Telemetry Row
          Row(
            children: [
              // 1. Current Glucose
              Expanded(
                child: _buildTelemetryColumn(
                  label: 'CURRENT GLUCOSE',
                  valueWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        (isDeviceDisconnected || result.currentCgm <= 0)
                            ? '---'
                            : result.currentCgm.toStringAsFixed(0),
                        style: const TextStyle(
                          color: CyberTheme.textWhite,
                          fontSize: 22.0,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 4.0),
                      const Text(
                        'mg/dL',
                        style: TextStyle(
                          color: CyberTheme.textMuted,
                          fontSize: 11.0,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. Trend Velocity
              Expanded(
                child: _buildVelocityColumn(isDeviceDisconnected ? 0.0 : result.velocityMgDlPerMin),
              ),

              // 3. Countdown Timer or Last Entry Tracker
              Expanded(
                child: _buildTimingColumn(),
              ),
            ],
          ),
          const SizedBox(height: 16.0),

          // Compact probability readout footer with active threshold visibility
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(8.0),
              border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
            ),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                isDeviceDisconnected
                    ? 'Awaiting BLE connection / GATT broadcast'
                    : (result.status == RiskStatus.warmingUp
                        ? 'Buffer: ${result.bufferCount} / 11 min (Warm-Up Guardrail Active)'
                        : 'Normal: ${(result.probNormal * 100).toStringAsFixed(1)}%  •  Hypo: ${(result.probHypo * 100).toStringAsFixed(1)}% (≥${(controller.hypoThreshold * 100).toStringAsFixed(0)}%)  •  Hyper: ${(result.probHyper * 100).toStringAsFixed(1)}% (≥${(controller.hyperThreshold * 100).toStringAsFixed(0)}%)'),
                style: TextStyle(
                  color: isDeviceDisconnected
                      ? CyberTheme.hyperAmber
                      : (result.status == RiskStatus.warmingUp
                          ? CyberTheme.warmingCyan
                          : CyberTheme.textMuted),
                  fontSize: 11.5,
                  fontWeight: (result.status == RiskStatus.warmingUp || isDeviceDisconnected)
                      ? FontWeight.w600
                      : FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimingColumn() {
    final controller = widget.controller;
    String label;
    String value;

    if (controller.dataSourceMode == DataSourceMode.inbuiltSimulator) {
      label = controller.pollingMode == PollingMode.edgeBattery
          ? 'NEXT 5-MIN READING IN'
          : 'NEXT DEMO TICK IN';
      value = controller.countdownMmSs;
    } else if (controller.dataSourceMode == DataSourceMode.manualInput) {
      label = 'LAST MANUAL ENTRY';
      if (controller.lastManualEntryTime != null) {
        final diff = DateTime.now().difference(controller.lastManualEntryTime!);
        final mins = diff.inMinutes;
        final secs = diff.inSeconds % 60;
        value = '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')} ago';
      } else {
        value = '---';
      }
    } else {
      label = 'NEXT GATT TICK';
      value = controller.isBleConnected ? 'Live' : '---';
    }

    return _buildTelemetryColumn(
      label: label,
      valueWidget: Text(
        value,
        style: const TextStyle(
          color: CyberTheme.primaryCyan,
          fontFamily: 'monospace',
          fontSize: 20.0,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildTelemetryColumn({
    required String label,
    required Widget valueWidget,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: const TextStyle(
              color: CyberTheme.textMuted,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
        ),
        const SizedBox(height: 4.0),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: valueWidget,
        ),
      ],
    );
  }

  Widget _buildVelocityColumn(double velocity) {
    IconData icon;
    Color color;
    if (velocity > 1.0) {
      icon = Icons.arrow_upward_rounded;
      color = velocity > 2.0 ? CyberTheme.hyperAmber : CyberTheme.normalGreen;
    } else if (velocity < -1.0) {
      icon = Icons.arrow_downward_rounded;
      color = velocity < -2.0 ? CyberTheme.hypoRed : CyberTheme.warmingCyan;
    } else {
      icon = Icons.arrow_forward_rounded;
      color = CyberTheme.normalGreen;
    }

    final sign = velocity >= 0.0 ? '+' : '';
    final velText = '$sign${velocity.toStringAsFixed(1)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'TREND VELOCITY',
            style: TextStyle(
              color: CyberTheme.textMuted,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
        ),
        const SizedBox(height: 4.0),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16.0, color: color),
              const SizedBox(width: 2.0),
              Text(
                velText,
                style: TextStyle(
                  color: color,
                  fontSize: 17.0,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 3.0),
              const Text(
                'mg/dL/min',
                style: TextStyle(
                  color: CyberTheme.textMuted,
                  fontSize: 9.0,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// CGM Telemetry History Card with fl_chart LineChart.
  Widget _buildCgmTelemetryHistoryCard() {
    final buffer = widget.controller.currentBuffer;

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'CGM TELEMETRY HISTORY',
                  style: TextStyle(
                    color: CyberTheme.textWhite,
                    fontSize: 13.0,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 3.0),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(10.0),
                ),
                child: Text(
                  '${buffer.length} / 48 Ticks',
                  style: const TextStyle(
                    color: CyberTheme.primaryCyan,
                    fontSize: 11.0,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16.0),
          SizedBox(
            height: 220.0,
            child: buffer.isEmpty
                ? const Center(
                    child: Text(
                      'Awaiting initial CGM reading...',
                      style: TextStyle(color: CyberTheme.textMuted, fontSize: 13.0),
                    ),
                  )
                : _buildLineChart(buffer),
          ),
        ],
      ),
    );
  }

  Widget _buildLineChart(List<dynamic> buffer) {
    final spots = <FlSpot>[];
    for (int i = 0; i < buffer.length; i++) {
      spots.add(FlSpot(i.toDouble(), buffer[i].cgm));
    }

    final maxX = math.max((buffer.length - 1).toDouble(), 10.0);

    return LineChart(
      LineChartData(
        minX: 0.0,
        maxX: maxX,
        minY: 40.0,
        maxY: 240.0,
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((spot) {
                return LineTooltipItem(
                  '${spot.y.toStringAsFixed(1)} mg/dL',
                  const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12.0,
                  ),
                );
              }).toList();
            },
          ),
        ),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 40,
          getDrawingHorizontalLine: (value) {
            return FlLine(
              color: const Color(0xFF1E293B),
              strokeWidth: 1.0,
            );
          },
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34.0,
              interval: 1.0,
              getTitlesWidget: (value, meta) {
                if (value == 70.0) {
                  return const Text(
                    '70',
                    style: TextStyle(color: CyberTheme.hypoRed, fontSize: 10.0, fontWeight: FontWeight.bold),
                  );
                } else if (value == 120.0) {
                  return const Text(
                    '120',
                    style: TextStyle(color: CyberTheme.textMuted, fontSize: 10.0),
                  );
                } else if (value == 180.0) {
                  return const Text(
                    '180',
                    style: TextStyle(color: CyberTheme.hyperAmber, fontSize: 10.0, fontWeight: FontWeight.bold),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: 70.0,
              color: CyberTheme.hypoRed.withValues(alpha: 0.6),
              strokeWidth: 1.2,
              dashArray: [6, 4],
            ),
            HorizontalLine(
              y: 180.0,
              color: CyberTheme.hyperAmber.withValues(alpha: 0.6),
              strokeWidth: 1.2,
              dashArray: [6, 4],
            ),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.25,
            color: CyberTheme.primaryCyan,
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: true,
              checkToShowDot: (spot, barData) {
                return spot == spots.last;
              },
              getDotPainter: (spot, percent, barData, index) {
                return FlDotCirclePainter(
                  radius: 4.5,
                  color: Colors.white,
                  strokeWidth: 2.5,
                  strokeColor: CyberTheme.primaryCyan,
                );
              },
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  CyberTheme.primaryCyan.withValues(alpha: 0.35),
                  CyberTheme.primaryCyan.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Compact Pharmacokinetics Card: Real-time active Insulin on Board (IOB)
  /// and Carbs on Board (COB) calculated from recursive EMA filtering.
  Widget _buildPharmacokineticsCard(PredictionResult result) {
    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PHARMACOKINETICS & ACTIVE METABOLITES',
            style: TextStyle(
              color: CyberTheme.textWhite,
              fontSize: 12.0,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 14.0),
          Row(
            children: [
              Expanded(
                child: _buildMetaboliteTile(
                  label: 'INSULIN ON BOARD (IOB)',
                  valueText: '${result.currentIob.toStringAsFixed(2)} U',
                  fillRatio: (result.currentIob / 5.0).clamp(0.0, 1.0),
                  accentColor: CyberTheme.primaryCyan,
                ),
              ),
              const SizedBox(width: 14.0),
              Expanded(
                child: _buildMetaboliteTile(
                  label: 'CARBS ON BOARD (COB)',
                  valueText: '${result.currentCob.toStringAsFixed(1)} g',
                  fillRatio: (result.currentCob / 60.0).clamp(0.0, 1.0),
                  accentColor: CyberTheme.hyperAmber,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetaboliteTile({
    required String label,
    required String valueText,
    required double fillRatio,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(12.0),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(10.0),
        border: Border.all(color: const Color(0xFF1E293B), width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              style: const TextStyle(
                color: CyberTheme.textMuted,
                fontSize: 9.0,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6.0),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valueText,
              style: TextStyle(
                color: accentColor,
                fontSize: 18.0,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 8.0),
          ClipRRect(
            borderRadius: BorderRadius.circular(4.0),
            child: LinearProgressIndicator(
              value: fillRatio,
              backgroundColor: const Color(0xFF1E293B),
              valueColor: AlwaysStoppedAnimation<Color>(accentColor),
              minHeight: 5.0,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 2: LOG (SEPARATE 5-MIN MANUAL INPUT)
  // =========================================================================
  Widget _buildLogTab() {
    final controller = widget.controller;
    final isManualMode = controller.dataSourceMode == DataSourceMode.manualInput;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isManualMode)
            _buildFullManualEntryForm()
          else
            _buildCarbInsulinOverlayForm(),
          const SizedBox(height: 18.0),
          _buildRecentLogFeed(),
          const SizedBox(height: 16.0),
        ],
      ),
    );
  }

  /// Overlay form used when in Inbuilt Simulator or Device API mode.
  Widget _buildCarbInsulinOverlayForm() {
    final controller = widget.controller;
    final sourceName = controller.dataSourceMode == DataSourceMode.inbuiltSimulator
        ? 'Inbuilt Simulator'
        : 'Device API';

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.cyanAccent.withValues(alpha: 0.4), width: 1.2),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.vaccines_rounded, color: CyberTheme.cyanAccent, size: 20.0),
              const SizedBox(width: 8.0),
              const Expanded(
                child: Text(
                  'Log Carbs & Insulin Overlay',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15.0,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6.0),
          Text(
            'Glucose is supplied automatically by $sourceName. Log meals and insulin doses below to inject into the next 5-minute tick.',
            style: const TextStyle(color: CyberTheme.textMuted, fontSize: 12.0, height: 1.3),
          ),
          const SizedBox(height: 16.0),

          // Inputs
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Carbs Intake (g)',
                  controller: _overlayCarbsCtrl,
                  hint: '0',
                ),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: _buildInputField(
                  label: 'Bolus Insulin (U)',
                  controller: _overlayBolusCtrl,
                  hint: '0.0',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12.0),

          // Quick Tap Chips
          Wrap(
            spacing: 6.0,
            runSpacing: 6.0,
            children: [
              _buildQuickChip('+15g', () => _addOverlayCarbs(15.0)),
              _buildQuickChip('+45g', () => _addOverlayCarbs(45.0)),
              _buildQuickChip('+75g', () => _addOverlayCarbs(75.0)),
              const SizedBox(width: 6.0),
              _buildQuickChip('+1U', () => _addOverlayBolus(1.0)),
              _buildQuickChip('+3U', () => _addOverlayBolus(3.0)),
              _buildQuickChip('+5U', () => _addOverlayBolus(5.0)),
            ],
          ),
          const SizedBox(height: 16.0),

          // Action Button
          ElevatedButton.icon(
            key: const Key('queue_intake_button'),
            onPressed: _queueOverlayIntake,
            icon: const Icon(Icons.add_task_rounded, size: 18.0),
            label: const Text(
              'Queue for Next 5-Min Tick',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.0),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: CyberTheme.cyanAccent,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
            ),
          ),
        ],
      ),
    );
  }

  void _addOverlayCarbs(double grams) {
    final curr = double.tryParse(_overlayCarbsCtrl.text) ?? 0.0;
    _overlayCarbsCtrl.text = (curr + grams).toStringAsFixed(0);
  }

  void _addOverlayBolus(double units) {
    final curr = double.tryParse(_overlayBolusCtrl.text) ?? 0.0;
    _overlayBolusCtrl.text = (curr + units).toStringAsFixed(1);
  }

  void _queueOverlayIntake() {
    final carbs = double.tryParse(_overlayCarbsCtrl.text) ?? 0.0;
    final bolus = double.tryParse(_overlayBolusCtrl.text) ?? 0.0;

    if (carbs < 0 || carbs > 300 || bolus < 0 || bolus > 30) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid intake: Carbs [0-300g], Bolus [0-30U]')),
      );
      return;
    }

    widget.controller.queueMealAndInsulin(carbs: carbs, bolus: bolus);
    _overlayCarbsCtrl.text = '0';
    _overlayBolusCtrl.text = '0.0';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Queued +${carbs.toStringAsFixed(0)}g Carbs • +${bolus.toStringAsFixed(1)}U Bolus for next tick')),
    );
  }

  /// Full 5-Min Manual Tick Entry Form used when in Pure Manual Input mode.
  Widget _buildFullManualEntryForm() {
    final controller = widget.controller;

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.manualViolet.withValues(alpha: 0.5), width: 1.5),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.edit_note_rounded, color: CyberTheme.manualViolet, size: 22.0),
              const SizedBox(width: 8.0),
              const Expanded(
                child: Text(
                  'Full 5-Min Manual Tick Entry',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15.0,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 3.0),
                decoration: BoxDecoration(
                  color: CyberTheme.manualViolet.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8.0),
                ),
                child: Text(
                  '${controller.bufferCount} / 48 Ticks',
                  style: const TextStyle(color: CyberTheme.manualViolet, fontSize: 11.0, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6.0),
          const Text(
            'Pure Manual Mode active. Simulator is OFF. Enter all 5-minute readings manually below.',
            style: TextStyle(color: CyberTheme.textMuted, fontSize: 12.0, height: 1.3),
          ),
          const SizedBox(height: 16.0),

          // 4 Inputs Row
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Current Glucose (mg/dL)',
                  controller: _manualCgmCtrl,
                  hint: '110.0',
                  key: const Key('manual_cgm_input'),
                ),
              ),
              const SizedBox(width: 10.0),
              Expanded(
                child: _buildInputField(
                  label: 'Carbs Intake (g)',
                  controller: _manualCarbsCtrl,
                  hint: '0.0',
                  key: const Key('manual_carbs_input'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10.0),
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Bolus Insulin (U)',
                  controller: _manualBolusCtrl,
                  hint: '0.0',
                  key: const Key('manual_bolus_input'),
                ),
              ),
              const SizedBox(width: 10.0),
              Expanded(
                child: _buildInputField(
                  label: 'Basal Rate (U/hr)',
                  controller: _manualBasalCtrl,
                  hint: '1.0',
                  key: const Key('manual_basal_input'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14.0),

          // Submit Primary Button
          ElevatedButton.icon(
            key: const Key('push_manual_tick_button'),
            onPressed: _submitManualTick,
            icon: const Icon(Icons.send_rounded, size: 16.0),
            label: const Text(
              'Push 5-Min Tick & Run ONNX Inference',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.0),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: CyberTheme.manualViolet,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
            ),
          ),
          const SizedBox(height: 12.0),

          // Helper Row: Seed 11 Normal Ticks & Clear Buffer
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('seed_11_ticks_button'),
                  onPressed: () async {
                    await controller.seedNormalTicks(110.0);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Seeded 11 normal ticks (110 mg/dL). DSP & ONNX ready!')),
                      );
                    }
                  },
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 14.0, color: CyberTheme.primaryCyan),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Seed 11 Normal Ticks (110 mg/dL)', style: TextStyle(color: CyberTheme.primaryCyan, fontSize: 11.0, fontWeight: FontWeight.bold)),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: CyberTheme.primaryCyan),
                    padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 8.0),
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              OutlinedButton.icon(
                key: const Key('clear_buffer_button'),
                onPressed: () {
                  controller.resetBuffer();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Ring buffer reset.')),
                  );
                },
                icon: const Icon(Icons.delete_sweep_rounded, size: 14.0, color: CyberTheme.hypoRed),
                label: const Text('Clear', style: TextStyle(color: CyberTheme.hypoRed, fontSize: 11.0, fontWeight: FontWeight.bold)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: CyberTheme.hypoRed),
                  padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _submitManualTick() async {
    final cgm = double.tryParse(_manualCgmCtrl.text);
    final carbs = double.tryParse(_manualCarbsCtrl.text);
    final bolus = double.tryParse(_manualBolusCtrl.text);
    final basal = double.tryParse(_manualBasalCtrl.text);

    if (cgm == null || cgm < 40 || cgm > 400) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error: CGM must be between 40 and 400 mg/dL')),
      );
      return;
    }
    if (carbs == null || carbs < 0 || carbs > 300) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error: Carbs must be between 0 and 300 g')),
      );
      return;
    }
    if (bolus == null || bolus < 0 || bolus > 30) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error: Bolus must be between 0 and 30 U')),
      );
      return;
    }
    if (basal == null || basal < 0 || basal > 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error: Basal must be between 0 and 10 U/hr')),
      );
      return;
    }

    try {
      await widget.controller.submitManualTick(
        cgm: cgm,
        carbs: carbs,
        bolus: bolus,
        basal: basal,
      );
      // Reset pulses
      _manualCarbsCtrl.text = '0.0';
      _manualBolusCtrl.text = '0.0';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pushed 5-min tick: ${cgm.toStringAsFixed(1)} mg/dL. Status: ${widget.controller.latestResult.status.displayTitle}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error pushing tick: $e')),
        );
      }
    }
  }

  Widget _buildInputField({
    required String label,
    required TextEditingController controller,
    required String hint,
    Key? key,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: const TextStyle(
              color: CyberTheme.textMuted,
              fontSize: 10.0,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 4.0),
        TextField(
          key: key,
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(color: Colors.white, fontSize: 13.0, fontWeight: FontWeight.bold),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white24),
            filled: true,
            fillColor: const Color(0xFF0F172A),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8.0),
              borderSide: const BorderSide(color: Color(0xFF1E293B)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8.0),
              borderSide: const BorderSide(color: Color(0xFF1E293B)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8.0),
              borderSide: const BorderSide(color: CyberTheme.primaryCyan),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 11.0, color: CyberTheme.cyanAccent)),
      backgroundColor: const Color(0xFF0F172A),
      side: const BorderSide(color: Color(0xFF1E293B)),
      padding: EdgeInsets.zero,
      onPressed: onTap,
    );
  }

  /// Recent 5-Min Log Feed showing last 8 ticks reverse chronologically.
  /// Consumes controller's authoritative single-source-of-truth TickLogEntry status.
  Widget _buildRecentLogFeed() {
    final recent = widget.controller.recentLogEntries;
    final timeFmt = DateFormat('HH:mm');

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'RECENT 5-MIN TICK HISTORY',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: CyberTheme.textWhite,
                    fontSize: 12.0,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              Text(
                'Last ${recent.length} Entries',
                style: const TextStyle(color: CyberTheme.textMuted, fontSize: 11.0),
              ),
            ],
          ),
          const SizedBox(height: 12.0),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16.0),
              child: Center(
                child: Text('No telemetry ticks recorded yet.', style: TextStyle(color: CyberTheme.textMuted, fontSize: 12.0)),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: recent.length,
              separatorBuilder: (_, __) => Divider(color: CyberTheme.cardBorder.withValues(alpha: 0.6), height: 1.0),
              itemBuilder: (ctx, i) {
                final entry = recent[i];
                final tick = entry.tick;
                final status = entry.status;
                final color = CyberTheme.statusColor(status);

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Row(
                    children: [
                      Text(
                        timeFmt.format(tick.timestamp),
                        style: const TextStyle(color: CyberTheme.textMuted, fontSize: 11.0, fontFamily: 'monospace'),
                      ),
                      const SizedBox(width: 10.0),
                      Flexible(
                        child: Text(
                          '${tick.cgm.toStringAsFixed(1)} mg/dL',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: color, fontSize: 13.0, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const Spacer(),
                      if (tick.carbs > 0) ...[
                        Text('+${tick.carbs.toStringAsFixed(0)}g C', style: const TextStyle(color: CyberTheme.hyperAmber, fontSize: 11.0, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 6.0),
                      ],
                      if (tick.bolus > 0) ...[
                        Text('+${tick.bolus.toStringAsFixed(1)}U B', style: const TextStyle(color: CyberTheme.primaryCyan, fontSize: 11.0, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 6.0),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6.0),
                        ),
                        child: Text(
                          CyberTheme.statusTitle(status),
                          style: TextStyle(color: color, fontSize: 9.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 3: SOURCE & SETUP (DATA INGESTION & RISK SCENARIOS)
  // =========================================================================
  Widget _buildSourceTab() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildDataSourceSelectorCard(),
          const SizedBox(height: 16.0),
          _buildSimulatorRiskScenarioLab(),
          const SizedBox(height: 16.0),
          _buildDeviceDiagnosticsCard(),
          const SizedBox(height: 16.0),
          _buildPatientCalibrationCard(),
          const SizedBox(height: 16.0),
        ],
      ),
    );
  }

  /// Data Source Selector: 3 distinct cards for Inbuilt Simulator, Manual Input, and Device API.
  Widget _buildDataSourceSelectorCard() {
    final controller = widget.controller;
    final currentMode = controller.dataSourceMode;

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DATA SOURCE ARCHITECTURE',
            style: TextStyle(
              color: CyberTheme.textWhite,
              fontSize: 13.0,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 6.0),
          const Text(
            'Switching sources cancels previous timers and resets the ring buffer to maintain strict data isolation.',
            style: TextStyle(color: CyberTheme.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 14.0),

          // Option A: Inbuilt CGM Simulator
          _buildSourceOptionTile(
            key: const Key('source_card_simulator'),
            icon: Icons.memory_rounded,
            title: 'Inbuilt CGM Simulator',
            subtitle: 'Offline physics microcontroller for testing & demos.',
            badge: 'OFFLINE PHYSICS',
            color: CyberTheme.cyanAccent,
            isSelected: currentMode == DataSourceMode.inbuiltSimulator,
            onTap: () => controller.setDataSourceMode(DataSourceMode.inbuiltSimulator),
          ),
          const SizedBox(height: 10.0),

          // Option B: Manual 5-Min Input
          _buildSourceOptionTile(
            key: const Key('source_card_manual'),
            icon: Icons.edit_calendar_rounded,
            title: 'Manual 5-Min Input',
            subtitle: '100% manual glucose, carb, and insulin entry every 5 minutes.',
            badge: 'PURE MANUAL',
            color: CyberTheme.manualViolet,
            isSelected: currentMode == DataSourceMode.manualInput,
            onTap: () => controller.setDataSourceMode(DataSourceMode.manualInput),
          ),
          const SizedBox(height: 10.0),

          // Option C: CGM Device API
          _buildSourceOptionTile(
            key: const Key('source_card_device'),
            icon: Icons.bluetooth_searching_rounded,
            title: 'CGM Device API (BLE / Health Connect)',
            subtitle: 'Connect real Dexcom/Libre GATT stream or Android Health Connect.',
            badge: 'HARDWARE / API',
            color: CyberTheme.hyperAmber,
            isSelected: currentMode == DataSourceMode.deviceApi,
            onTap: () => controller.setDataSourceMode(DataSourceMode.deviceApi),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceOptionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required String badge,
    required Color color,
    required bool isSelected,
    required VoidCallback onTap,
    Key? key,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(12.0),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.12) : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(12.0),
          border: Border.all(
            color: isSelected ? color : const Color(0xFF1E293B),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: isSelected ? color : CyberTheme.textMuted, size: 22.0),
            const SizedBox(width: 12.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: isSelected ? Colors.white : CyberTheme.textMuted,
                            fontSize: 13.0,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6.0),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(color: color, fontSize: 9.0, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4.0),
                  Text(
                    subtitle,
                    style: const TextStyle(color: CyberTheme.textMuted, fontSize: 11.0, height: 1.25),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Simulator Risk Scenario Lab: Trigger real physiological pharmacokinetic stress tests.
  Widget _buildSimulatorRiskScenarioLab() {
    final controller = widget.controller;
    final isSimulatorActive = controller.dataSourceMode == DataSourceMode.inbuiltSimulator;

    return Opacity(
      opacity: isSimulatorActive ? 1.0 : 0.45,
      child: Container(
        decoration: BoxDecoration(
          color: CyberTheme.card,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
        ),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.science_rounded, color: CyberTheme.primaryCyan, size: 20.0),
                const SizedBox(width: 8.0),
                const Expanded(
                  child: Text(
                    'SIMULATOR RISK SCENARIO LAB',
                    style: TextStyle(
                      color: CyberTheme.textWhite,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                if (!isSimulatorActive)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6.0),
                    ),
                    child: const Text('DISABLED', style: TextStyle(color: Colors.redAccent, fontSize: 9.0, fontWeight: FontWeight.bold)),
                  ),
              ],
            ),
            const SizedBox(height: 6.0),
            const Text(
              'Drives real glucose/insulin kinetics through the DSP + ONNX FiLM model (no fake alarms).',
              style: TextStyle(color: CyberTheme.textMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 14.0),

            // 3 Scenario Buttons
            ElevatedButton.icon(
              key: const Key('scenario_normal_button'),
              onPressed: isSimulatorActive
                  ? () {
                      controller.triggerSimulatorScenario(SimScenario.normalBaseline);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Triggered Normal Baseline Scenario (112 mg/dL pull).')),
                      );
                    }
                  : null,
              icon: const Icon(Icons.check_circle_outline_rounded, color: CyberTheme.normalGreen, size: 16.0),
              label: const Text('Normal Baseline (Smooth Relaxation)', style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 10.0),
              ),
            ),
            const SizedBox(height: 8.0),
            ElevatedButton.icon(
              key: const Key('scenario_hypo_button'),
              onPressed: isSimulatorActive
                  ? () {
                      controller.triggerSimulatorScenario(SimScenario.induceHypoCrash);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Triggered Hypo Crash (Heavy 5.5U bolus injected).')),
                      );
                    }
                  : null,
              icon: const Icon(Icons.trending_down_rounded, color: CyberTheme.hypoRed, size: 16.0),
              label: const Text('Induce Hypo Crash (Heavy Bolus)', style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: CyberTheme.hypoRed,
                padding: const EdgeInsets.symmetric(vertical: 10.0),
              ),
            ),
            const SizedBox(height: 8.0),
            ElevatedButton.icon(
              key: const Key('scenario_hyper_button'),
              onPressed: isSimulatorActive
                  ? () {
                      controller.triggerSimulatorScenario(SimScenario.induceHyperSpike);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Triggered Hyper Spike (Unbolused 80g meal injected).')),
                      );
                    }
                  : null,
              icon: const Icon(Icons.trending_up_rounded, color: CyberTheme.hyperAmber, size: 16.0),
              label: const Text('Induce Hyper Spike (Unbolused Meal)', style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: CyberTheme.hyperAmber,
                padding: const EdgeInsets.symmetric(vertical: 10.0),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Device API Diagnostics Card.
  Widget _buildDeviceDiagnosticsCard() {
    final controller = widget.controller;

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'DEVICE API & HEALTH CONNECT DIAGNOSTICS',
            style: TextStyle(
              color: CyberTheme.textWhite,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10.0),
          _buildDiagRow('Standard BLE CGM UUID', '0000181F-0000-1000-8000-00805F9B34FB'),
          _buildDiagRow('Dexcom Proprietary UUID', '0000FEBC-0000-1000-8000-00805F9B34FB'),
          _buildDiagRow('Measurement Characteristic', '00002AA7-0000-1000-8000-00805F9B34FB'),
          _buildDiagRow('Health Connect Status', 'Supported (Permissions Ready)'),
          _buildDiagRow('Hardware Connection', controller.isBleConnected ? 'Connected' : 'No Sensor Paired (0 fake ticks)'),
          const SizedBox(height: 12.0),
          OutlinedButton.icon(
            onPressed: () => controller.scanBleDevice(),
            icon: const Icon(Icons.bluetooth_searching_rounded, size: 16.0, color: CyberTheme.hyperAmber),
            label: const Text('Scan for CGM Sensors', style: TextStyle(color: CyberTheme.hyperAmber, fontWeight: FontWeight.bold, fontSize: 12.0)),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: CyberTheme.hyperAmber),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140.0,
            child: Text(label, style: const TextStyle(color: CyberTheme.textMuted, fontSize: 10.5, fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontFamily: 'monospace')),
          ),
        ],
      ),
    );
  }

  /// Patient Profile Calibration Card.
  Widget _buildPatientCalibrationCard() {
    final controller = widget.controller;

    // Static vector math: [Age_Norm, BMI_Norm, ISF]
    final ageNorm = ((controller.age - 40.0) / 15.0).clamp(-3.0, 3.0);
    final bmiNorm = ((controller.bmi - 25.0) / 5.0).clamp(-3.0, 3.0);

    return Container(
      decoration: BoxDecoration(
        color: CyberTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: CyberTheme.cardBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'PATIENT FiLM CALIBRATION PROFILE',
            style: TextStyle(
              color: CyberTheme.textWhite,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6.0),
          const Text(
            'Calibrates the 5-variable static tensor conditioning the neural GRU FiLM layers.',
            style: TextStyle(color: CyberTheme.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 14.0),

          // Inputs
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Age (years)',
                  controller: _ageCtrl,
                  hint: '22',
                ),
              ),
              const SizedBox(width: 10.0),
              Expanded(
                child: _buildInputField(
                  label: 'BMI (kg/m²)',
                  controller: _bmiCtrl,
                  hint: '22.0',
                ),
              ),
              const SizedBox(width: 10.0),
              Expanded(
                child: _buildInputField(
                  label: 'Calibrated ISF',
                  controller: _isfCtrl,
                  hint: '-0.950',
                ),
              ),
            ],
          ),
          // Baseline Normalization Cohort Parameters
          const SizedBox(height: 12.0),
          Row(
            children: [
              Expanded(
                child: _buildInputField(
                  label: 'Cohort CGM Mean',
                  controller: _baseMeanCtrl,
                  hint: '140.0',
                ),
              ),
              const SizedBox(width: 10.0),
              Expanded(
                child: _buildInputField(
                  label: 'Cohort CGM Std',
                  controller: _baseStdCtrl,
                  hint: '45.0',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14.0),

          // Configurable Clinical Alert Thresholds
          const Text(
            'CLINICAL ALERT THRESHOLDS (NO ARGMAX)',
            style: TextStyle(
              color: CyberTheme.textWhite,
              fontSize: 11.0,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 6.0),
          Wrap(
            spacing: 8.0,
            runSpacing: 6.0,
            children: [
              ActionChip(
                key: const Key('preset_balanced_thresholds'),
                label: const Text('Balanced Default (0.55 / 0.55)', style: TextStyle(fontSize: 10.5, color: CyberTheme.cyanAccent)),
                backgroundColor: (controller.hypoThreshold - 0.55).abs() < 0.01 &&
                        (controller.hyperThreshold - 0.55).abs() < 0.01
                    ? CyberTheme.cyanAccent.withValues(alpha: 0.18)
                    : const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFF1E293B)),
                onPressed: () {
                  controller.updateThresholds(hypoThreshold: 0.55, hyperThreshold: 0.55);
                },
              ),
              ActionChip(
                key: const Key('preset_strict_thresholds'),
                label: const Text('Strict Outlier (0.77 / 0.81)', style: TextStyle(fontSize: 10.5, color: CyberTheme.hyperAmber)),
                backgroundColor: (controller.hypoThreshold - 0.77).abs() < 0.01 &&
                        (controller.hyperThreshold - 0.81).abs() < 0.01
                    ? CyberTheme.hyperAmber.withValues(alpha: 0.18)
                    : const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFF1E293B)),
                onPressed: () {
                  controller.updateThresholds(hypoThreshold: 0.77, hyperThreshold: 0.81);
                },
              ),
            ],
          ),
          const SizedBox(height: 8.0),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: Text(
                  'Hypo Risk Threshold',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: CyberTheme.textMuted, fontSize: 11.0),
                ),
              ),
              const SizedBox(width: 8.0),
              Text(
                '${controller.hypoThreshold.toStringAsFixed(2)} (${(controller.hypoThreshold * 100).toStringAsFixed(0)}%)',
                style: const TextStyle(color: CyberTheme.hypoRed, fontSize: 11.0, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
              ),
            ],
          ),
          Slider(
            key: const Key('hypo_threshold_slider'),
            value: controller.hypoThreshold.clamp(0.30, 0.90),
            min: 0.30,
            max: 0.90,
            divisions: 60,
            activeColor: CyberTheme.hypoRed,
            inactiveColor: const Color(0xFF1E293B),
            onChanged: (val) {
              controller.updateThresholds(
                hypoThreshold: double.parse(val.toStringAsFixed(2)),
                hyperThreshold: controller.hyperThreshold,
              );
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: Text(
                  'Hyper Risk Threshold',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: CyberTheme.textMuted, fontSize: 11.0),
                ),
              ),
              const SizedBox(width: 8.0),
              Text(
                '${controller.hyperThreshold.toStringAsFixed(2)} (${(controller.hyperThreshold * 100).toStringAsFixed(0)}%)',
                style: const TextStyle(color: CyberTheme.hyperAmber, fontSize: 11.0, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
              ),
            ],
          ),
          Slider(
            key: const Key('hyper_threshold_slider'),
            value: controller.hyperThreshold.clamp(0.30, 0.90),
            min: 0.30,
            max: 0.90,
            divisions: 60,
            activeColor: CyberTheme.hyperAmber,
            inactiveColor: const Color(0xFF1E293B),
            onChanged: (val) {
              controller.updateThresholds(
                hypoThreshold: controller.hypoThreshold,
                hyperThreshold: double.parse(val.toStringAsFixed(2)),
              );
            },
          ),
          const SizedBox(height: 8.0),

          // Vector Preview
          Container(
            padding: const EdgeInsets.all(10.0),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(8.0),
              border: Border.all(color: const Color(0xFF1E293B)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Static & Baseline Conditioning Preview:', style: TextStyle(color: CyberTheme.textMuted, fontSize: 10.0, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4.0),
                Text(
                  'Age_Norm: ${ageNorm.toStringAsFixed(3)}  |  BMI_Norm: ${bmiNorm.toStringAsFixed(3)}  |  ISF: ${controller.calibratedIsf.toStringAsFixed(3)}',
                  style: const TextStyle(color: CyberTheme.primaryCyan, fontSize: 11.0, fontFamily: 'monospace', fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2.0),
                Text(
                  'CGM Cohort: μ=${controller.baselineCgmMean.toStringAsFixed(1)}, σ=${controller.baselineCgmStd.toStringAsFixed(1)}',
                  style: const TextStyle(color: CyberTheme.textMuted, fontSize: 10.5, fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12.0),

          // Save Calibration Button
          ElevatedButton(
            onPressed: () {
              final age = double.tryParse(_ageCtrl.text);
              final bmi = double.tryParse(_bmiCtrl.text);
              final isf = double.tryParse(_isfCtrl.text);
              final baseMean = double.tryParse(_baseMeanCtrl.text);
              final baseStd = double.tryParse(_baseStdCtrl.text);

              controller.updateProfile(
                age: age,
                bmi: bmi,
                calibratedIsf: isf,
                baselineCgmMean: baseMean,
                baselineCgmStd: baseStd,
              );
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Patient FiLM & baseline parameters updated & persisted.')),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E293B),
              foregroundColor: CyberTheme.primaryCyan,
              padding: const EdgeInsets.symmetric(vertical: 10.0),
            ),
            child: const Text('Save & Recalibrate FiLM Tensor', style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
