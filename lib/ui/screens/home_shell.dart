import 'package:flutter/material.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'history_screen.dart';
import 'monitor_screen.dart';
import 'settings_screen.dart';

/// Clean 2-tab patient workspace (Monitor + History) with minimal top header and Settings icon.
class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final Color pillColor = controller.mode == TrackingMode.apiVirtualDevice
                ? AppTheme.emerald
                : (controller.mode == TrackingMode.apiExternal
                    ? AppTheme.accentCyan
                    : AppTheme.amber);

            return Column(
              children: [
                // Minimal top header (no Material AppBar)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 10.0, 12.0, 6.0),
                  child: Row(
                    children: [
                      const Text(
                        'NeuroCGM',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 19.0,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 10.0),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
                          decoration: BoxDecoration(
                            color: pillColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12.0),
                            border: Border.all(color: pillColor.withValues(alpha: 0.4)),
                          ),
                          child: Text(
                            controller.mode.label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: pillColor,
                              fontSize: 11.0,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        key: const Key('settings_button'),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => SettingsScreen(controller: controller),
                            ),
                          );
                        },
                        icon: const Icon(Icons.settings_rounded, color: AppTheme.textMuted),
                        tooltip: 'Settings',
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: _tabIndex == 0
                      ? MonitorScreen(controller: controller)
                      : HistoryScreen(controller: controller),
                ),

                // Clean 2-tab bottom navigation bar
                Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF0F172A),
                    border: Border(top: BorderSide(color: AppTheme.cardBorder, width: 1.2)),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildNavItem(
                          key: const Key('tab_monitor'),
                          index: 0,
                          icon: Icons.monitor_heart_rounded,
                          label: 'Monitor',
                        ),
                      ),
                      const SizedBox(width: 8.0),
                      Expanded(
                        child: _buildNavItem(
                          key: const Key('tab_history'),
                          index: 1,
                          icon: Icons.history_rounded,
                          label: 'History',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required Key key,
    required int index,
    required IconData icon,
    required String label,
  }) {
    final selected = _tabIndex == index;
    final color = selected ? AppTheme.accentCyan : AppTheme.textMuted;

    return GestureDetector(
      key: key,
      onTap: () => setState(() => _tabIndex = index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: selected ? AppTheme.accentCyan.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(14.0),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 20.0),
            const SizedBox(width: 8.0),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 13.0,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
