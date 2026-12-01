import 'package:flutter/material.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Hidden developer audit & diagnostics modal opened after tapping Version 5 times in Settings.
class DevDiagnosticsSheet extends StatelessWidget {
  final AppController controller;

  const DevDiagnosticsSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, AppController controller) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (_) => DevDiagnosticsSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final forecast = controller.latestForecast;
        final baseline = controller.baseline;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20.0, 16.0, 20.0, 24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40.0,
                    height: 4.0,
                    decoration: BoxDecoration(
                      color: AppTheme.cardBorder,
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),
                ),
                const SizedBox(height: 14.0),
                const Row(
                  children: [
                    Icon(Icons.terminal_rounded, color: AppTheme.accentCyan, size: 18.0),
                    SizedBox(width: 8.0),
                    Expanded(
                      child: Text(
                        'Developer Diagnostics (Read-Only)',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 15.0,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14.0),

                // Model & Baseline Audit Card
                Container(
                  padding: const EdgeInsets.all(14.0),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(12.0),
                    border: Border.all(color: AppTheme.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ONNX & DSP STATE',
                        style: TextStyle(
                          color: AppTheme.accentCyan,
                          fontSize: 11.0,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8.0),
                      _diagRow(
                        'Softmax Output',
                        'N=${forecast.probNormal.toStringAsFixed(3)} | '
                        'Lo=${forecast.probHypo.toStringAsFixed(3)} | '
                        'Hi=${forecast.probHyper.toStringAsFixed(3)}',
                      ),
                      _diagRow(
                        'Locked Thresholds',
                        'Hypo >= ${baseline.hypoThreshold.toStringAsFixed(2)} | '
                        'Hyper >= ${baseline.hyperThreshold.toStringAsFixed(2)}',
                      ),
                      _diagRow(
                        'Internal ISF',
                        baseline.internalIsf.toStringAsFixed(3),
                      ),
                      _diagRow(
                        'Baseline CGM',
                        'mean=${baseline.cgmMean.toStringAsFixed(1)}, '
                        'std=${baseline.cgmStd.toStringAsFixed(1)}',
                      ),
                      _diagRow(
                        'Ring Buffer Fill',
                        '${controller.bufferCount} / 48 slots',
                      ),
                      _diagRow(
                        'Last HTTP Sync',
                        controller.mode == TrackingMode.manual
                            ? 'N/A (Manual Mode)'
                            : 'HTTP ${controller.lastHttpStatusCode ?? "---"} '
                              '(${controller.lastHttpLatencyMs ?? "--"} ms)',
                      ),
                    ],
                  ),
                ),

                if (controller.mode == TrackingMode.apiVirtualDevice &&
                    controller.isVirtualServerRunning) ...[
                  const SizedBox(height: 16.0),
                  const Text(
                    'VIRTUAL DEVICE HTTP STRESS TRIGGERS',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11.0,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 8.0),
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 8.0,
                    children: [
                      OutlinedButton(
                        key: const Key('dev_trigger_hypo'),
                        onPressed: () async {
                          await controller.triggerVirtualScenario('induce_hypo');
                          if (context.mounted) Navigator.pop(context);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.crimson,
                          side: const BorderSide(color: AppTheme.crimson),
                        ),
                        child: const Text('Trigger Hypo Crash'),
                      ),
                      OutlinedButton(
                        key: const Key('dev_trigger_hyper'),
                        onPressed: () async {
                          await controller.triggerVirtualScenario('induce_hyper');
                          if (context.mounted) Navigator.pop(context);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.amber,
                          side: const BorderSide(color: AppTheme.amber),
                        ),
                        child: const Text('Trigger Hyper Spike'),
                      ),
                      OutlinedButton(
                        key: const Key('dev_trigger_reset'),
                        onPressed: () async {
                          await controller.triggerVirtualScenario('reset_normal');
                          if (context.mounted) Navigator.pop(context);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.emerald,
                          side: const BorderSide(color: AppTheme.emerald),
                        ),
                        child: const Text('Reset to Normal'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _diagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120.0,
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 11.5,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
