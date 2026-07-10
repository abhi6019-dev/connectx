import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'connection_screen.dart';

/// Application entry point.
///
/// Forces landscape orientation and enables immersive full-screen mode
/// before launching the widget tree, ensuring zero visual distractions
/// during gameplay.
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to landscape for a proper gamepad layout.
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]).then((_) {
    // Hide status bar + navigation bar for immersive gaming.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    runApp(const ConnectXApp());
  });
}

/// Root widget — configures the global dark theme used across all screens.
class ConnectXApp extends StatelessWidget {
  const ConnectXApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ConnectX Gamepad',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0A0F),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6C63FF),
          brightness: Brightness.dark,
        ),
      ),
      home: const ConnectionScreen(),
    );
  }
}
