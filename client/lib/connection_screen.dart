import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'providers/connection_provider.dart';
import 'gamepad_screen.dart';

/// Initial screen presented on app launch.
///
/// Provides a glassmorphic card where the user enters the IP address and
/// UDP port of their Linux PC running ConnectX.  Uses [ConsumerStatefulWidget]
/// to reactively respond to [ConnectionState] changes from [connectionProvider].
class ConnectionScreen extends ConsumerStatefulWidget {
  const ConnectionScreen({super.key});

  @override
  ConsumerState<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends ConsumerState<ConnectionScreen>
    with SingleTickerProviderStateMixin {
  final _ipController   = TextEditingController();
  final _portController = TextEditingController(text: '8080');
  final _formKey        = GlobalKey<FormState>();

  late final AnimationController _fadeCtrl;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _fadeCtrl.forward();
  }

  @override
  void dispose() {
    _ipController.dispose();
    _portController.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------
  // Validation
  // ------------------------------------------------------------------

  String? _validateIp(String? value) {
    if (value == null || value.trim().isEmpty) return 'IP address is required';
    final parts = value.trim().split('.');
    if (parts.length != 4) return 'Invalid IPv4 format (e.g. 192.168.1.42)';
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return 'Invalid IPv4 octet: $p';
    }
    return null;
  }

  String? _validatePort(String? value) {
    if (value == null || value.trim().isEmpty) return 'Port is required';
    final port = int.tryParse(value.trim());
    if (port == null || port < 1 || port > 65535) return 'Port must be 1–65535';
    return null;
  }

  // ------------------------------------------------------------------
  // Connect action
  // ------------------------------------------------------------------

  Future<void> _connect() async {
    if (!_formKey.currentState!.validate()) return;
    HapticFeedback.mediumImpact();

    final ip   = _ipController.text.trim();
    final port = int.parse(_portController.text.trim());

    await ref.read(connectionProvider.notifier).connect(ip, port);

    final status = ref.read(connectionProvider).status;
    if (!mounted) return;

    if (status == ConnectionStatus.connected) {
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => const GamepadScreen(),
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
          transitionDuration: const Duration(milliseconds: 400),
        ),
      );
    }
  }

  // ------------------------------------------------------------------
  // Build
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final connection = ref.watch(connectionProvider);
    final scheme     = Theme.of(context).colorScheme;
    final isLoading  = connection.isConnecting;
    final errorMsg   = connection.errorMessage;

    return Scaffold(
      body: Stack(
        children: [
          // ── Ambient background glow ────────────────────────────────
          Positioned.fill(
            child: CustomPaint(painter: _BackgroundPainter(scheme.primary)),
          ),

          // ── Connection card ────────────────────────────────────────
          Center(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Container(
                width: 420,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.12),
                      blurRadius: 60,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // ── Branding ────────────────────────────────
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              scheme.primary.withValues(alpha: 0.8),
                              scheme.primary.withValues(alpha: 0.2),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.4),
                              blurRadius: 20,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.sports_esports_rounded,
                          size: 34,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'ConnectX',
                        style: GoogleFonts.outfit(
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'VIRTUAL GAMEPAD',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          color: scheme.primary.withValues(alpha: 0.7),
                          letterSpacing: 4,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 36),

                      // ── IP Field ─────────────────────────────────
                      _buildTextField(
                        controller: _ipController,
                        label: 'Server IP Address',
                        hint: '192.168.1.42',
                        icon: Icons.lan_rounded,
                        validator: _validateIp,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        scheme: scheme,
                      ),
                      const SizedBox(height: 14),

                      // ── Port Field ───────────────────────────────
                      _buildTextField(
                        controller: _portController,
                        label: 'UDP Port',
                        hint: '8080',
                        icon: Icons.settings_ethernet_rounded,
                        validator: _validatePort,
                        keyboardType: TextInputType.number,
                        scheme: scheme,
                      ),

                      // ── Error message ─────────────────────────────
                      if (errorMsg != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: scheme.error.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: scheme.error.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.error_outline_rounded,
                                  size: 16, color: scheme.error),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  errorMsg,
                                  style: TextStyle(
                                      color: scheme.error, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 26),

                      // ── Connect Button ────────────────────────────
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          key: const Key('connect-button'),
                          onPressed: isLoading ? null : _connect,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: scheme.primary,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor:
                                scheme.primary.withValues(alpha: 0.35),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 0,
                          ),
                          child: isLoading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.5, color: Colors.white),
                                )
                              : Text(
                                  'Connect',
                                  style: GoogleFonts.outfit(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required String? Function(String?) validator,
    required TextInputType keyboardType,
    required ColorScheme scheme,
  }) {
    return TextFormField(
      controller: controller,
      validator: validator,
      keyboardType: keyboardType,
      style: GoogleFonts.robotoMono(fontSize: 15, color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),
    );
  }
}

/// Draws the full-screen ambient background with two overlapping radial glows.
class _BackgroundPainter extends CustomPainter {
  const _BackgroundPainter(this.primary);
  final Color primary;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF07070F),
    );
    canvas.drawCircle(
      Offset(size.width * 0.3, size.height * 0.4),
      size.width * 0.4,
      Paint()
        ..color = primary.withValues(alpha: 0.06)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 80),
    );
    canvas.drawCircle(
      Offset(size.width * 0.75, size.height * 0.6),
      size.width * 0.3,
      Paint()
        ..color = primary.withValues(alpha: 0.04)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60),
    );
  }

  @override
  bool shouldRepaint(covariant _BackgroundPainter old) => old.primary != primary;
}
