import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'screens/home_screen.dart';
import 'services/desktop_tray.dart';
import 'services/privacy_monitor_service.dart';
import 'services/voice_alert_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initDesktopTray();
  runApp(const VeriCallApp());
}

class VeriCallApp extends StatelessWidget {
  const VeriCallApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => PrivacyMonitorService(voiceAlert: VoiceAlertService())..init(),
      child: MaterialApp(
        title: 'DeepShield',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.light(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: const Color(0xFFEBF3FF),
          colorScheme: const ColorScheme.light(
            primary: Color(0xFF1574F6),
            onPrimary: Colors.white,
            secondary: Color(0xFF00B87C),
            surface: Colors.white,
            onSurface: Color(0xFF0F1D3A),
            error: Color(0xFFEF4444),
            outline: Color(0xFFD0E0F7),
          ),
          dividerColor: const Color(0xFFE2ECF8),
          textTheme: ThemeData.light().textTheme.apply(
                bodyColor: const Color(0xFF0F1D3A),
                displayColor: const Color(0xFF0F1D3A),
              ),
        ),
        home: const HomeScreen(),
      ),
    );
  }
}
