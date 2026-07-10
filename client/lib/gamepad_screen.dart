import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'connection_screen.dart';
import 'providers/connection_provider.dart';
import 'providers/gamepad_provider.dart';
import 'udp_service.dart';
import 'widgets/action_button.dart';
import 'widgets/bumper_trigger.dart';
import 'widgets/dpad_widget.dart';
import 'widgets/joystick.dart';

/// The primary game controller screen — a high-fidelity Xbox 360 layout.
///
/// ### Layout (landscape)
/// ```
/// ┌─[LT]──[LB]─────────────────────────────────[RB]──[RT]─┐
/// │                                                         │
/// │  [D-Pad]    [View] [Guide] [Menu]    [Y]               │
/// │                                   [X]   [B]             │
/// │  [L-Stick]                           [A]               │
/// │                                          [R-Stick]     │
/// └─────────────────────────────────────────────────────────┘
/// ```
///
/// ### Input pipeline
/// All user input flows through [GamepadNotifier] (Riverpod), which both
/// updates the UI state and transmits the appropriate UDP packet.
///
/// ### Key-hold mechanism
/// A [Timer.periodic] at 20 Hz re-transmits both stick positions while they
/// are off-centre, sustaining the server's axis values between finger movements.
class GamepadScreen extends ConsumerStatefulWidget {
  const GamepadScreen({super.key});

  @override
  ConsumerState<GamepadScreen> createState() => _GamepadScreenState();
}

class _GamepadScreenState extends ConsumerState<GamepadScreen>
    with SingleTickerProviderStateMixin {

  Timer? _repeatTimer;

  @override
  void initState() {
    super.initState();
    // 20 Hz repeat timer — re-transmits stick positions to sustain axis hold
    _repeatTimer = Timer.periodic(
      const Duration(milliseconds: 50),
      _onRepeatTick,
    );
  }

  @override
  void dispose() {
    _repeatTimer?.cancel();
    super.dispose();
  }

  void _onRepeatTick(Timer _) {
    final state = ref.read(gamepadProvider);
    final udp   = UdpService.instance;
    if (!udp.isConnected) return;

    final leftActive  = state.lx != 0.0 || state.ly != 0.0;
    final rightActive = state.rx != 0.0 || state.ry != 0.0;

    if (leftActive)  udp.sendLeftStick(state.lx, state.ly);
    if (rightActive) udp.sendRightStick(state.rx, state.ry);
  }

  Future<void> _disconnect() async {
    _repeatTimer?.cancel();
    ref.read(gamepadProvider.notifier).reset();
    ref.read(connectionProvider.notifier).disconnect();

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const ConnectionScreen(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
        transitionDuration: const Duration(milliseconds: 300),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state  = ref.watch(gamepadProvider);
    final notifier = ref.read(gamepadProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFF07070F),
      body: SafeArea(
        child: Stack(
          children: [
            // ── Ambient background glow ──────────────────────────────
            Positioned.fill(
              child: CustomPaint(
                painter: _ControllerBgPainter(scheme.primary),
              ),
            ),

            // ── Main controller layout ───────────────────────────────
            Column(
              children: [
                // ── Top row: LT / LB ──────────────── RB / RT ──────
                _TopRow(state: state, notifier: notifier, scheme: scheme),

                // ── Middle row: Left section / Center / Right section ─
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Left controller section
                      Expanded(
                        flex: 5,
                        child: _LeftSection(
                          state:    state,
                          notifier: notifier,
                          scheme:   scheme,
                        ),
                      ),

                      // Center cluster (View / Guide / Menu)
                      _CenterCluster(
                        state:    state,
                        notifier: notifier,
                        scheme:   scheme,
                      ),

                      // Right controller section
                      Expanded(
                        flex: 5,
                        child: _RightSection(
                          state:    state,
                          notifier: notifier,
                          scheme:   scheme,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // ── Disconnect button ─────────────────────────────────────
            Positioned(
              top: 6,
              right: 10,
              child: _DisconnectButton(onDisconnect: _disconnect),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top row — LT / LB / bumpers / triggers
// ---------------------------------------------------------------------------

class _TopRow extends StatelessWidget {
  const _TopRow({
    required this.state,
    required this.notifier,
    required this.scheme,
  });

  final GamepadState state;
  final GamepadNotifier notifier;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          // Left side: LT then LB
          TriggerButton(
            label: 'LT',
            value: state.lt,
            width: 56,
            height: 40,
            color: scheme.primary,
            onChanged: (v) => notifier.updateTriggers(lt: v),
          ),
          const SizedBox(width: 8),
          BumperButton(
            label: 'LB',
            isPressed: state.btnLB,
            width: 72,
            height: 32,
            color: scheme.primary,
            onPressed:  () => notifier.setButton(ConnectXPacket.btnLB, pressed: true),
            onReleased: () => notifier.setButton(ConnectXPacket.btnLB, pressed: false),
          ),

          const Spacer(),

          // Right side: RB then RT
          BumperButton(
            label: 'RB',
            isPressed: state.btnRB,
            width: 72,
            height: 32,
            color: scheme.primary,
            onPressed:  () => notifier.setButton(ConnectXPacket.btnRB, pressed: true),
            onReleased: () => notifier.setButton(ConnectXPacket.btnRB, pressed: false),
          ),
          const SizedBox(width: 8),
          TriggerButton(
            label: 'RT',
            value: state.rt,
            width: 56,
            height: 40,
            color: scheme.primary,
            onChanged: (v) => notifier.updateTriggers(rt: v),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Left section — D-pad + Left stick
// ---------------------------------------------------------------------------

class _LeftSection extends StatelessWidget {
  const _LeftSection({
    required this.state,
    required this.notifier,
    required this.scheme,
  });

  final GamepadState state;
  final GamepadNotifier notifier;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // D-pad at top-left
          DPadWidget(
            size: 108,
            color: scheme.primary,
            onChanged: (up, down, left, right) =>
                notifier.updateDpad(up: up, down: down, left: left, right: right),
          ),

          // Left thumbstick at bottom-left
          _StickWithLabel(
            label: 'L',
            size: 130,
            onChanged: notifier.updateLeftStick,
            onRelease: notifier.releaseLeftStick,
            onPress: () => notifier.setButton(ConnectXPacket.btnL3, pressed: true),
            onPressRelease: () =>
                notifier.setButton(ConnectXPacket.btnL3, pressed: false),
            color: scheme.primary,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Right section — ABXY cluster + Right stick
// ---------------------------------------------------------------------------

class _RightSection extends StatelessWidget {
  const _RightSection({
    required this.state,
    required this.notifier,
    required this.scheme,
  });

  final GamepadState state;
  final GamepadNotifier notifier;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 16, bottom: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // ABXY diamond cluster at top-right
          _AbxyCluster(state: state, notifier: notifier),

          // Right thumbstick at bottom-right
          _StickWithLabel(
            label: 'R',
            size: 130,
            onChanged: notifier.updateRightStick,
            onRelease: notifier.releaseRightStick,
            onPress: () => notifier.setButton(ConnectXPacket.btnR3, pressed: true),
            onPressRelease: () =>
                notifier.setButton(ConnectXPacket.btnR3, pressed: false),
            color: scheme.primary,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Center cluster — View / Guide / Menu
// ---------------------------------------------------------------------------

class _CenterCluster extends StatelessWidget {
  const _CenterCluster({
    required this.state,
    required this.notifier,
    required this.scheme,
  });

  final GamepadState state;
  final GamepadNotifier notifier;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Guide / Xbox button
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                scheme.primary.withValues(alpha: 0.9),
                scheme.primary.withValues(alpha: 0.4),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.5),
                blurRadius: 16,
                spreadRadius: 2,
              ),
            ],
          ),
          child: const Icon(Icons.sports_esports_rounded,
              size: 24, color: Colors.white),
        ),
        const SizedBox(height: 16),
        // View + Menu row
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CenterButton(
              icon: Icons.crop_square_rounded,
              label: 'View',
              isPressed: state.btnSelect,
              size: 34,
              onPressed: () =>
                  notifier.setButton(ConnectXPacket.btnSelect, pressed: true),
              onReleased: () =>
                  notifier.setButton(ConnectXPacket.btnSelect, pressed: false),
            ),
            const SizedBox(width: 12),
            CenterButton(
              icon: Icons.menu_rounded,
              label: 'Menu',
              isPressed: state.btnStart,
              size: 34,
              onPressed: () =>
                  notifier.setButton(ConnectXPacket.btnStart, pressed: true),
              onReleased: () =>
                  notifier.setButton(ConnectXPacket.btnStart, pressed: false),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Label
        Text(
          'ConnectX',
          style: GoogleFonts.outfit(
            fontSize: 9,
            color: Colors.white.withValues(alpha: 0.2),
            letterSpacing: 2,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// ABXY Diamond cluster
// ---------------------------------------------------------------------------

class _AbxyCluster extends StatelessWidget {
  const _AbxyCluster({required this.state, required this.notifier});

  final GamepadState state;
  final GamepadNotifier notifier;

  @override
  Widget build(BuildContext context) {
    const double cs  = 172; // cluster bounding square
    const double bs  = 58;  // button size
    const double mid = (cs - bs) / 2;

    return SizedBox(
      width: cs,
      height: cs,
      child: Stack(
        children: [
          // Y — top (yellow)
          Positioned(
            top: 0,
            left: mid,
            child: ActionButton(
              label: 'Y',
              color: const Color(0xFFFFD740),
              isPressed: state.btnY,
              size: bs,
              onPressed:  () => notifier.setButton(ConnectXPacket.btnY, pressed: true),
              onReleased: () => notifier.setButton(ConnectXPacket.btnY, pressed: false),
            ),
          ),
          // X — left (blue)
          Positioned(
            left: 0,
            top: mid,
            child: ActionButton(
              label: 'X',
              color: const Color(0xFF42A5F5),
              isPressed: state.btnX,
              size: bs,
              onPressed:  () => notifier.setButton(ConnectXPacket.btnX, pressed: true),
              onReleased: () => notifier.setButton(ConnectXPacket.btnX, pressed: false),
            ),
          ),
          // B — right (red)
          Positioned(
            right: 0,
            top: mid,
            child: ActionButton(
              label: 'B',
              color: const Color(0xFFEF5350),
              isPressed: state.btnB,
              size: bs,
              onPressed:  () => notifier.setButton(ConnectXPacket.btnB, pressed: true),
              onReleased: () => notifier.setButton(ConnectXPacket.btnB, pressed: false),
            ),
          ),
          // A — bottom (green)
          Positioned(
            bottom: 0,
            left: mid,
            child: ActionButton(
              label: 'A',
              color: const Color(0xFF66BB6A),
              isPressed: state.btnA,
              size: bs,
              onPressed:  () => notifier.setButton(ConnectXPacket.btnA, pressed: true),
              onReleased: () => notifier.setButton(ConnectXPacket.btnA, pressed: false),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Thumbstick with L/R label and L3/R3 tap-to-press
// ---------------------------------------------------------------------------

class _StickWithLabel extends StatelessWidget {
  const _StickWithLabel({
    required this.label,
    required this.size,
    required this.onChanged,
    required this.onRelease,
    required this.onPress,
    required this.onPressRelease,
    required this.color,
  });

  final String label;
  final double size;
  final void Function(double x, double y) onChanged;
  final VoidCallback onRelease;
  final VoidCallback onPress;
  final VoidCallback onPressRelease;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTapDown:   (_) { HapticFeedback.heavyImpact(); onPress(); },
          onTapUp:     (_) => onPressRelease(),
          onTapCancel: onPressRelease,
          child: Joystick(
            size: size,
            onChanged: onChanged,
            onRelease: onRelease,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${label}3',
          style: TextStyle(
            fontSize: 9,
            color: color.withValues(alpha: 0.3),
            letterSpacing: 1.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Disconnect button
// ---------------------------------------------------------------------------

class _DisconnectButton extends StatelessWidget {
  const _DisconnectButton({required this.onDisconnect});
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onDisconnect,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.link_off_rounded,
                size: 13, color: Colors.white.withValues(alpha: 0.35)),
            const SizedBox(width: 5),
            Text(
              'DISCONNECT',
              style: TextStyle(
                fontSize: 9,
                letterSpacing: 1.5,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Background painter — subtle controller body silhouette glow
// ---------------------------------------------------------------------------

class _ControllerBgPainter extends CustomPainter {
  const _ControllerBgPainter(this.primary);
  final Color primary;

  @override
  void paint(Canvas canvas, Size size) {
    // Left glow — left stick zone
    canvas.drawCircle(
      Offset(size.width * 0.2, size.height * 0.7),
      size.width * 0.22,
      Paint()
        ..color = primary.withValues(alpha: 0.05)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 50),
    );
    // Right glow — ABXY zone
    canvas.drawCircle(
      Offset(size.width * 0.8, size.height * 0.35),
      size.width * 0.22,
      Paint()
        ..color = primary.withValues(alpha: 0.05)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 50),
    );
    // Centre thin separator line
    canvas.drawLine(
      Offset(size.width / 2, size.height * 0.05),
      Offset(size.width / 2, size.height * 0.95),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.03)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _ControllerBgPainter old) =>
      old.primary != primary;
}
