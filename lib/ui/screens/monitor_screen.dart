import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../models/cgm_tick.dart';
import '../../models/forecast_state.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Patient-facing live Monitor screen adapting cleanly to External API, Local Virtual CGM,
/// or Manual 5-Minute Tracking mode with zero cross-mode clutter.
class MonitorScreen extends StatefulWidget {
  final AppController controller;

  const MonitorScreen({super.key, required this.controller});

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  final TextEditingController _manualGlucoseCtrl = TextEditingController();
  final TextEditingController _manualCarbsCtrl = TextEditingController(text: '0');
  final TextEditingController _manualInsulinCtrl = TextEditingController(text: '0');

  @override
  void dispose() {
    _manualGlucoseCtrl.dispose();
    _manualCarbsCtrl.dispose();
    _manualInsulinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final forecast = controller.latestForecast;
    final statusColor = AppTheme.statusColor(forecast.status);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.mode == TrackingMode.apiVirtualDevice) ...[
            _buildFastForwardBar(controller),
            const SizedBox(height: 12.0),
          ],
          if (forecast.status == ClinicalStatus.offline) ...[
            _buildOfflineBanner(controller, forecast.errorMessage),
            const SizedBox(height: 12.0),
          ],
          _buildHeroCard(controller, forecast, statusColor),
          const SizedBox(height: 14.0),
          _buildGlucoseChartCard(controller.recentReadings),
          const SizedBox(height: 14.0),
          _buildActiveMetabolitesStrip(forecast),
          const SizedBox(height: 14.0),
          if (controller.mode == TrackingMode.manual)
            _buildManualCheckInCard(controller)
          else
            _buildApiEventButton(context, controller),
          const SizedBox(height: 12.0),
        ],
      ),
    );
  }

  Widget _buildFastForwardBar(AppController controller) {
    final isFastForward = controller.paceSeconds == 5;

    return Container(
      padding: const EdgeInsets.all(8.0),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(14.0),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildPaceButton(
              key: const Key('pace_live_button'),
              label: 'Live (5 min)',
              selected: !isFastForward,
              onTap: () => controller.setVirtualPace(300),
            ),
          ),
          const SizedBox(width: 6.0),
          Expanded(
            child: _buildPaceButton(
              key: const Key('pace_fast_button'),
              label: 'Fast-Forward (5 sec)',
              selected: isFastForward,
              onTap: () => controller.setVirtualPace(5),
            ),
          ),
          const SizedBox(width: 6.0),
          OutlinedButton(
            key: const Key('virtual_step_button'),
            onPressed: () => controller.stepVirtualDeviceNow(),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.accentCyan,
              side: const BorderSide(color: AppTheme.accentCyan),
              padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('+5m Step', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _buildPaceButton({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: selected ? AppTheme.accentCyan : Colors.transparent,
          borderRadius: BorderRadius.circular(10.0),
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.black : AppTheme.textMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOfflineBanner(AppController controller, String? message) {
    return Container(
      padding: const EdgeInsets.all(14.0),
      decoration: BoxDecoration(
        color: AppTheme.amber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14.0),
        border: Border.all(color: AppTheme.amber.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, color: AppTheme.amber, size: 20.0),
          const SizedBox(width: 10.0),
          Expanded(
            child: Text(
              message ?? 'Sensor connection lost.',
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12.0),
            ),
          ),
          const SizedBox(width: 8.0),
          ElevatedButton(
            key: const Key('retry_api_button'),
            onPressed: () => controller.refreshFromApi(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.amber,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
              minimumSize: Size.zero,
            ),
            child: const Text('Retry', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroCard(AppController controller, ForecastResult forecast, Color statusColor) {
    final bool isManual = controller.mode == TrackingMode.manual;
    final String timingLabel = isManual ? 'NEXT CHECK-IN' : 'NEXT READING';
    final String glucoseText = (forecast.status == ClinicalStatus.offline || forecast.currentCgm <= 0)
        ? '---'
        : forecast.currentCgm.toStringAsFixed(0);

    return Container(
      padding: const EdgeInsets.all(18.0),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(18.0),
        border: Border.all(color: statusColor.withValues(alpha: 0.55), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: statusColor.withValues(alpha: 0.16),
            blurRadius: 18.0,
            spreadRadius: 1.0,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10.0),
            ),
            child: Text(
              '30-MINUTE OUTLOOK',
              style: TextStyle(
                color: statusColor,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(height: 12.0),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              forecast.status.monitorTitle,
              style: TextStyle(
                color: statusColor,
                fontSize: 32.0,
                fontWeight: FontWeight.w900,
                height: 1.05,
              ),
            ),
          ),
          const SizedBox(height: 6.0),
          Text(
            forecast.status.clinicalSubtitle,
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5, height: 1.35),
          ),
          const SizedBox(height: 16.0),
          const Divider(color: AppTheme.cardBorder, height: 1.0),
          const SizedBox(height: 14.0),
          Row(
            children: [
              Expanded(
                child: _buildMetricCell(
                  label: 'GLUCOSE',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        glucoseText,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 24.0,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 3.0),
                      const Text('mg/dL', style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5)),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _buildMetricCell(
                  label: 'TREND',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_trendIcon(forecast.trendLabel), color: AppTheme.accentCyan, size: 16.0),
                      const SizedBox(width: 4.0),
                      Flexible(
                        child: Text(
                          forecast.trendLabel,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _buildMetricCell(
                  label: timingLabel,
                  child: Text(
                    controller.countdownMmSs,
                    style: const TextStyle(
                      color: AppTheme.accentCyan,
                      fontSize: 18.0,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCell({required String label, required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: const TextStyle(
              color: AppTheme.textMuted,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
        ),
        const SizedBox(height: 4.0),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: child,
        ),
      ],
    );
  }

  IconData _trendIcon(String trend) {
    if (trend == 'Rising Fast') return Icons.keyboard_double_arrow_up_rounded;
    if (trend == 'Rising') return Icons.trending_up_rounded;
    if (trend == 'Falling Fast') return Icons.keyboard_double_arrow_down_rounded;
    if (trend == 'Falling') return Icons.trending_down_rounded;
    return Icons.trending_flat_rounded;
  }

  Widget _buildGlucoseChartCard(List<CGMTick> readings) {
    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: Text(
                  '4-HOUR GLUCOSE TREND',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 12.0,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              const Text(
                '70–180 mg/dL',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
              ),
            ],
          ),
          const SizedBox(height: 14.0),
          SizedBox(
            height: 190.0,
            child: readings.isEmpty
                ? const Center(
                    child: Text(
                      'Waiting for initial readings...',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                    ),
                  )
                : _buildChart(readings),
          ),
        ],
      ),
    );
  }

  Widget _buildChart(List<CGMTick> readings) {
    final spots = <FlSpot>[
      for (int i = 0; i < readings.length; i++) FlSpot(i.toDouble(), readings[i].cgm),
    ];
    final maxX = math.max((readings.length - 1).toDouble(), 10.0);

    return LineChart(
      LineChartData(
        minX: 0.0,
        maxX: maxX,
        minY: 40.0,
        maxY: 250.0,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 50,
          getDrawingHorizontalLine: (_) => const FlLine(color: Color(0xFF1E293B), strokeWidth: 1.0),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32.0,
              interval: 1.0,
              getTitlesWidget: (value, _) {
                if (value == 70.0) {
                  return const Text('70', style: TextStyle(color: AppTheme.crimson, fontSize: 10.0, fontWeight: FontWeight.bold));
                }
                if (value == 180.0) {
                  return const Text('180', style: TextStyle(color: AppTheme.amber, fontSize: 10.0, fontWeight: FontWeight.bold));
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(y: 70.0, color: AppTheme.crimson.withValues(alpha: 0.5), strokeWidth: 1.2, dashArray: [5, 4]),
            HorizontalLine(y: 180.0, color: AppTheme.amber.withValues(alpha: 0.5), strokeWidth: 1.2, dashArray: [5, 4]),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.25,
            color: AppTheme.accentCyan,
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: true,
              checkToShowDot: (spot, _) => spot == spots.last,
              getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                radius: 4.0,
                color: Colors.white,
                strokeWidth: 2.0,
                strokeColor: AppTheme.accentCyan,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppTheme.accentCyan.withValues(alpha: 0.25),
                  AppTheme.accentCyan.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveMetabolitesStrip(ForecastResult forecast) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14.0),
            decoration: BoxDecoration(
              color: AppTheme.card,
              borderRadius: BorderRadius.circular(14.0),
              border: Border.all(color: AppTheme.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Active Insulin', style: TextStyle(color: AppTheme.textMuted, fontSize: 11.0, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4.0),
                Text(
                  '${forecast.currentIob.toStringAsFixed(2)} U',
                  style: const TextStyle(color: AppTheme.accentCyan, fontSize: 18.0, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12.0),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14.0),
            decoration: BoxDecoration(
              color: AppTheme.card,
              borderRadius: BorderRadius.circular(14.0),
              border: Border.all(color: AppTheme.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Active Carbs', style: TextStyle(color: AppTheme.textMuted, fontSize: 11.0, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4.0),
                Text(
                  '${forecast.currentCob.toStringAsFixed(1)} g',
                  style: const TextStyle(color: AppTheme.amber, fontSize: 18.0, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildManualCheckInCard(AppController controller) {
    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: Text(
                  '5-Minute Check-In',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppTheme.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                controller.countdownMmSs,
                style: const TextStyle(color: AppTheme.amber, fontSize: 12.0, fontFamily: 'monospace', fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 12.0),
          Row(
            children: [
              Expanded(
                child: _buildCheckInField(
                  key: const Key('manual_cgm_field'),
                  label: 'Glucose (mg/dL)',
                  controller: _manualGlucoseCtrl,
                  hint: '120',
                ),
              ),
              const SizedBox(width: 8.0),
              Expanded(
                child: _buildCheckInField(
                  key: const Key('manual_carbs_field'),
                  label: 'Carbs (g)',
                  controller: _manualCarbsCtrl,
                  hint: '0',
                ),
              ),
              const SizedBox(width: 8.0),
              Expanded(
                child: _buildCheckInField(
                  key: const Key('manual_insulin_field'),
                  label: 'Insulin (U)',
                  controller: _manualInsulinCtrl,
                  hint: '0',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12.0),
          ElevatedButton(
            key: const Key('log_reading_button'),
            onPressed: () => _handleManualLog(controller),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentCyan,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
            ),
            child: const Text('Log Reading', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _buildCheckInField({
    required Key key,
    required String label,
    required TextEditingController controller,
    required String hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, style: const TextStyle(color: AppTheme.textMuted, fontSize: 10.5, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 4.0),
        TextField(
          key: key,
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white24),
            filled: true,
            fillColor: AppTheme.background,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 9.0),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0), borderSide: const BorderSide(color: AppTheme.cardBorder)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0), borderSide: const BorderSide(color: AppTheme.cardBorder)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0), borderSide: const BorderSide(color: AppTheme.accentCyan)),
          ),
        ),
      ],
    );
  }

  Future<void> _handleManualLog(AppController controller) async {
    final cgm = double.tryParse(_manualGlucoseCtrl.text.trim());
    final carbs = double.tryParse(_manualCarbsCtrl.text.trim()) ?? 0.0;
    final insulin = double.tryParse(_manualInsulinCtrl.text.trim()) ?? 0.0;

    if (cgm == null || cgm < 40 || cgm > 400) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid glucose reading (40–400 mg/dL).')),
      );
      return;
    }

    try {
      await controller.submitManualReading(cgm: cgm, carbs: carbs, insulin: insulin);
      _manualGlucoseCtrl.clear();
      _manualCarbsCtrl.text = '0';
      _manualInsulinCtrl.text = '0';
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Widget _buildApiEventButton(BuildContext context, AppController controller) {
    return OutlinedButton.icon(
      key: const Key('open_meal_insulin_sheet'),
      onPressed: () => _showMealInsulinSheet(context, controller),
      icon: const Icon(Icons.add_circle_outline_rounded, size: 18.0),
      label: const Text('Log Meal or Insulin', style: TextStyle(fontWeight: FontWeight.w700)),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppTheme.accentCyan,
        side: const BorderSide(color: AppTheme.accentCyan),
        padding: const EdgeInsets.symmetric(vertical: 14.0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.0)),
      ),
    );
  }

  Future<void> _showMealInsulinSheet(BuildContext context, AppController controller) {
    final carbsCtrl = TextEditingController(text: '0');
    final bolusCtrl = TextEditingController(text: '0');

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20.0,
            20.0,
            20.0,
            MediaQuery.of(sheetCtx).viewInsets.bottom + 24.0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Log Meal or Insulin',
                style: TextStyle(color: AppTheme.textPrimary, fontSize: 16.0, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14.0),
              Row(
                children: [
                  Expanded(
                    child: _buildCheckInField(
                      key: const Key('sheet_carbs_field'),
                      label: 'Carbs (g)',
                      controller: carbsCtrl,
                      hint: '45',
                    ),
                  ),
                  const SizedBox(width: 12.0),
                  Expanded(
                    child: _buildCheckInField(
                      key: const Key('sheet_insulin_field'),
                      label: 'Insulin (U)',
                      controller: bolusCtrl,
                      hint: '3.0',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16.0),
              ElevatedButton(
                key: const Key('submit_meal_insulin_button'),
                onPressed: () async {
                  final c = double.tryParse(carbsCtrl.text.trim()) ?? 0.0;
                  final b = double.tryParse(bolusCtrl.text.trim()) ?? 0.0;
                  try {
                    await controller.logMealOrInsulin(carbs: c, bolus: b);
                    if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                  } catch (e) {
                    if (sheetCtx.mounted) {
                      ScaffoldMessenger.of(sheetCtx).showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.accentCyan,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 13.0),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
                ),
                child: const Text('Submit Entry', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      carbsCtrl.dispose();
      bolusCtrl.dispose();
    });
  }
}
