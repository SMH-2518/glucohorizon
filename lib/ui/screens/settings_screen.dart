import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/dev_diagnostics_sheet.dart';

/// Patient-safe Settings view with active source metadata, masked API credentials,
/// source switching, and 5-tap unlock for hidden developer diagnostics.
class SettingsScreen extends StatefulWidget {
  final AppController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _revealKey = false;
  int _versionTapCount = 0;

  void _handleVersionTap() {
    _versionTapCount++;
    if (_versionTapCount >= 5) {
      _versionTapCount = 0;
      DevDiagnosticsSheet.show(context, widget.controller);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final baseline = controller.baseline;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        key: const Key('settings_back_button'),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                      const SizedBox(width: 12.0),
                      const Text(
                        'Settings',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 20.0,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20.0),

                  // Active Data Source & Baseline Summary
                  Container(
                    padding: const EdgeInsets.all(16.0),
                    decoration: BoxDecoration(
                      color: AppTheme.card,
                      borderRadius: BorderRadius.circular(16.0),
                      border: Border.all(color: AppTheme.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'CONNECTION & BASELINE',
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11.0,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 12.0),
                        _infoRow('Active Source', controller.mode.label),
                        _infoRow('Baseline Profile', baseline.baselineSource),
                        if (baseline.historyDaysSynced > 0)
                          _infoRow('Synced History', '${baseline.historyDaysSynced} days'),
                        if (controller.mode != TrackingMode.manual) ...[
                          const Divider(color: AppTheme.cardBorder, height: 22.0),
                          _infoRow('Endpoint', controller.baseUrl),
                          Row(
                            children: [
                              const SizedBox(
                                width: 115.0,
                                child: Text(
                                  'API Key',
                                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  _revealKey ? controller.apiKey : controller.maskedApiKey,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontSize: 12.5,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const Key('reveal_api_key_button'),
                                icon: Icon(
                                  _revealKey ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                                  color: AppTheme.textMuted,
                                  size: 18.0,
                                ),
                                onPressed: () => setState(() => _revealKey = !_revealKey),
                              ),
                              IconButton(
                                key: const Key('copy_api_key_button'),
                                icon: const Icon(Icons.copy_rounded, color: AppTheme.accentCyan, size: 18.0),
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: controller.apiKey));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('API Key copied to clipboard.')),
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16.0),

                  ElevatedButton.icon(
                    key: const Key('switch_source_button'),
                    onPressed: () async {
                      await controller.switchSourceAndRecalibrate();
                      if (context.mounted) {
                        Navigator.pop(context);
                      }
                    },
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('Switch Data Source / Recalibrate', style: TextStyle(fontWeight: FontWeight.w800)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.cardElevated,
                      foregroundColor: AppTheme.accentCyan,
                      padding: const EdgeInsets.symmetric(vertical: 14.0),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14.0),
                        side: const BorderSide(color: AppTheme.cardBorder),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24.0),

                  // App Version Row with secret 5-tap unlock
                  GestureDetector(
                    key: const Key('app_version_tile'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _handleVersionTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
                      decoration: BoxDecoration(
                        color: AppTheme.card,
                        borderRadius: BorderRadius.circular(14.0),
                        border: Border.all(color: AppTheme.cardBorder),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('App Version', style: TextStyle(color: AppTheme.textMuted, fontSize: 13.0)),
                          Text(
                            'Version 1.0.0',
                            style: TextStyle(color: AppTheme.textPrimary, fontSize: 13.0, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115.0,
            child: Text(label, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
