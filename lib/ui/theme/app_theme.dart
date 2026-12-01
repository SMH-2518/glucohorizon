import 'package:flutter/material.dart';
import '../../models/forecast_state.dart';

/// Refined dark cyber-medical theme tokens for patient-facing views.
class AppTheme {
  static const Color background = Color(0xFF0B1120);
  static const Color card = Color(0xFF111827);
  static const Color cardElevated = Color(0xFF162032);
  static const Color cardBorder = Color(0xFF1E293B);
  static const Color accentCyan = Color(0xFF38BDF8);
  static const Color emerald = Color(0xFF10B981);
  static const Color crimson = Color(0xFFEF4444);
  static const Color amber = Color(0xFFF59E0B);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textMuted = Color(0xFF94A3B8);

  static Color statusColor(ClinicalStatus status) {
    switch (status) {
      case ClinicalStatus.inRange:
        return emerald;
      case ClinicalStatus.lowRisk30m:
      case ClinicalStatus.lowNow:
        return crimson;
      case ClinicalStatus.highRisk30m:
      case ClinicalStatus.highNow:
      case ClinicalStatus.offline:
        return amber;
    }
  }
}
