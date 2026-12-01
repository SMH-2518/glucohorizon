import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/forecast_state.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Clean reverse-chronological patient glucose history log consuming the exact
/// single-source-of-truth status assigned in [AppController].
class HistoryScreen extends StatelessWidget {
  final AppController controller;

  const HistoryScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final entries = controller.historyEntries;
    final fmt = DateFormat('HH:mm');

    if (entries.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: Text(
            'No logged glucose readings yet.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
          ),
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      itemCount: entries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10.0),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final tick = entry.tick;
        final color = AppTheme.statusColor(entry.status);

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
          decoration: BoxDecoration(
            color: AppTheme.card,
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: AppTheme.cardBorder),
          ),
          child: Row(
            children: [
              Text(
                fmt.format(tick.timestamp),
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 12.0,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${tick.cgm.toStringAsFixed(0)} mg/dL',
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 15.0,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (tick.carbs > 0 || tick.bolus > 0) ...[
                      const SizedBox(height: 2.0),
                      Wrap(
                        spacing: 8.0,
                        children: [
                          if (tick.carbs > 0)
                            Text(
                              '+${tick.carbs.toStringAsFixed(0)} g carbs',
                              style: const TextStyle(color: AppTheme.amber, fontSize: 11.0, fontWeight: FontWeight.w600),
                            ),
                          if (tick.bolus > 0)
                            Text(
                              '+${tick.bolus.toStringAsFixed(1)} U insulin',
                              style: const TextStyle(color: AppTheme.accentCyan, fontSize: 11.0, fontWeight: FontWeight.w600),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8.0),
                ),
                child: Text(
                  entry.status.badgeLabel,
                  style: TextStyle(
                    color: color,
                    fontSize: 11.0,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
