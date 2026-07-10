import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'connection_screen.dart';

/// Application entry point.
///
/// - Wraps the entire widget tree in [ProviderScope] (required for Riverpod).
/// - Forces landscape orientation for the gamepad layout.
/// - Enables immersive full-screen mode (hides status bar + nav bar).
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]).then((_) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    runApp(const ProviderScope(child: ConnectXApp()));
  });
}

/// Root widget — configures the global dark theme for all screens.
class ConnectXApp extends StatelessWidget {
  const ConnectXApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ConnectX Gamepad',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF07070F),
        textTheme: GoogleFonts.outfitTextTheme(ThemeData.dark().textTheme),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6C63FF),
          brightness: Brightness.dark,
        ).copyWith(
          surface: const Color(0xFF0D0D1A),
        ),
      ),
      home: const ConnectionScreen(),
    );
  }
}
