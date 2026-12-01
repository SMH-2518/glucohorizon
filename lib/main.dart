import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'state/app_controller.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/setup_flow_screen.dart';
import 'ui/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppTheme.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final controller = AppController();
  runApp(NeuroCgmApp(controller: controller));
}

/// Root Application Widget routing cleanly between onboarding setup and the active monitor workspace.
class NeuroCgmApp extends StatelessWidget {
  final AppController controller;

  const NeuroCgmApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NeuroCGM',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppTheme.background,
        colorScheme: const ColorScheme.dark(
          primary: AppTheme.accentCyan,
          surface: AppTheme.card,
        ),
        useMaterial3: true,
      ),
      home: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          return controller.isSetupComplete
              ? HomeShell(controller: controller)
              : SetupFlowScreen(controller: controller);
        },
      ),
    );
  }
}
