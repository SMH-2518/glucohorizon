import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'state/cgm_controller.dart';
import 'ui/dashboard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Set dark system navigation bar & status bar overlays for cyber-medical immersion
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: CyberTheme.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final controller = CgmController();
  runApp(NeuroCgmApp(controller: controller));
}

/// Root Application Widget for NeuroCGM Edge Forecasting.
class NeuroCgmApp extends StatelessWidget {
  final CgmController controller;

  const NeuroCgmApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NeuroCGM Edge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: CyberTheme.background,
        colorScheme: const ColorScheme.dark(
          primary: CyberTheme.primaryCyan,
          surface: CyberTheme.card,
        ),
        useMaterial3: true,
      ),
      home: DashboardScreen(controller: controller),
    );
  }
}
