import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'connection_screen.dart';
import 'udp_service.dart';
import 'widgets/action_button.dart';
import 'widgets/joystick.dart';

/// The primary game-controller screen.
///
/// ### Screen Layout (landscape)
/// ```
/// ┌────────────────────────┬──────────────────────────────────────┐
/// │        MOVE            │                LOOK                  │
/// │                        │                                      │
/// │     [Joystick]         │         (touchpad surface)           │
/// │   W                    │                                      │
/// │ A   D                  │                   [Y] attack         │
/// │   S                    │               [X]     [B] crouch     │
/// │                        │                   [A] jump           │
/// └────────────────────────┴──────────────────────────────────────┘
/// ```
///
/// ### Input pipeline
/// 1. Joystick drag → [_onJoystickChanged] → [UdpService.sendJoystick]
/// 2. Touchpad drag → [GestureDetector.onPanUpdate] → [UdpService.sendMouse]
/// 3. Button press/release → [_onButtonChanged] → [UdpService.sendButtons]
///
/// ### Key-hold mechanism
/// A [Timer.periodic] at 20 Hz re-transmits the joystick position while
/// the stick is off-centre.  Without this the server would release WASD
/// after the first packet, since the evdev key-repeat subsystem is not
/// used — the server only updates state on each received packet.
class GamepadScreen extends StatefulWidget {
  const GamepadScreen({super.key});

  @override
  State<GamepadScreen> createState() => _GamepadScreenState();
}

class _GamepadScreenState extends State<GamepadScreen> {
  // ── Dependencies ──────────────────────────────────────────────────────────

  final UdpService _udp = UdpService.instance;

  // ── Joystick state ────────────────────────────────────────────────────────

  double _jx = 0.0;
  double _jy = 0.0;

  /// Periodic timer re-transmits the joystick position at 20 Hz while the
  /// stick is held off-centre.  Ensures the server registers continuous
  /// WASD hold-down input, not just the initial touch event.
  Timer? _joystickRepeatTimer;

  // ── Button state ──────────────────────────────────────────────────────────

  bool _isAPressed = false;
  bool _isBPressed = false;
  bool _isXPressed = false;
  bool _isYPressed = false;

  // ── Connection health ─────────────────────────────────────────────────────

  /// Whether the disconnect banner is visible.
  bool _showDisconnectBanner = false;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();

    // Fire joystick state at 20 Hz while off-centre so the server
    // sustains WASD key-hold events without requiring an evdev repeat.
    _joystickRepeatTimer = Timer.periodic(
      const Duration(milliseconds: 50), // 20 Hz
      _onJoystickTick,
    );
  }

  @override
  void dispose() {
    _joystickRepeatTimer?.cancel();
    super.dispose();
  }

  // ── Joystick callbacks ────────────────────────────────────────────────────

  /// Called by the [Joystick] widget on every pointer drag frame.
  void _onJoystickChanged(double x, double y) {
    _jx = x;
    _jy = y;
    _udp.sendJoystick(x, y);
  }

  /// Called when the user lifts their finger off the joystick.
  void _onJoystickReleased() {
    _jx = 0.0;
    _jy = 0.0;
    // Explicit zero packet so the server immediately releases WASD.
    _udp.sendJoystick(0.0, 0.0);
  }

  /// Periodic callback — re-transmits the joystick position at 20 Hz.
  void _onJoystickTick(Timer _) {
    if (_jx != 0.0 || _jy != 0.0) {
      _udp.sendJoystick(_jx, _jy);
    }
  }

  // ── Button callbacks ──────────────────────────────────────────────────────

  /// Toggle the given button's pressed state and transmit the bitmask.
  void _onButtonChanged(String label, {required bool pressed}) {
    // Trigger haptic feedback on press, not release.
    if (pressed) HapticFeedback.lightImpact();

    setState(() {
      switch (label) {
        case 'A':
          _isAPressed = pressed;
        case 'B':
          _isBPressed = pressed;
        case 'X':
          _isXPressed = pressed;
        case 'Y':
          _isYPressed = pressed;
      }
    });

    _udp.sendButtons(
      isAPressed: _isAPressed,
      isBPressed: _isBPressed,
      isXPressed: _isXPressed,
      isYPressed: _isYPressed,
    );
  }

  // ── Disconnect logic ──────────────────────────────────────────────────────

  /// Gracefully tear down the connection and navigate back to [ConnectionScreen].
  Future<void> _disconnect() async {
    _joystickRepeatTimer?.cancel();
    _udp.dispose();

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

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // ── Main two-panel layout ─────────────────────────────────────────
          Row(
            children: [
              // Left panel: joystick
              Expanded(
                flex: 2,
                child: _JoystickPanel(
                  onChanged: _onJoystickChanged,
                  onRelease: _onJoystickReleased,
                ),
              ),

              // Right panel: touchpad + action buttons
              Expanded(
                flex: 3,
                child: _TouchpadPanel(
                  isAPressed: _isAPressed,
                  isBPressed: _isBPressed,
                  isXPressed: _isXPressed,
                  isYPressed: _isYPressed,
                  onButtonChanged: _onButtonChanged,
                  onPanUpdate: (details) {
                    _udp.sendMouse(details.delta.dx, details.delta.dy);
                  },
                ),
              ),
            ],
          ),

          // ── Top-right disconnect button ───────────────────────────────────
          Positioned(
            top: 8,
            right: 8,
            child: GestureDetector(
              onTap: _disconnect,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.link_off_rounded,
                      size: 14,
                      color: Colors.white.withOpacity(0.45),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'DISCONNECT',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withOpacity(0.45),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Joystick Panel (left side)
// ---------------------------------------------------------------------------

/// Left-side panel housing the virtual joystick and WASD directional hints.
class _JoystickPanel extends StatelessWidget {
  const _JoystickPanel({
    required this.onChanged,
    required this.onRelease,
  });

  final void Function(double x, double y) onChanged;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(color: Colors.white.withOpacity(0.05)),
        ),
      ),
      child: Stack(
        children: [
          // Zone label
          Positioned(
            top: 14,
            left: 0,
            right: 0,
            child: _ZoneLabel(label: 'MOVE', color: primary),
          ),

          // Joystick + WASD guide-letters centred
          Center(
            child: SizedBox(
              width: 220,
              height: 220,
              child: Stack(
                children: [
                  // Direction hint letters at the four compass points
                  _KeyHint(letter: 'W', alignment: Alignment.topCenter),
                  _KeyHint(letter: 'A', alignment: Alignment.centerLeft),
                  _KeyHint(letter: 'S', alignment: Alignment.bottomCenter),
                  _KeyHint(letter: 'D', alignment: Alignment.centerRight),

                  // Joystick centred inside the hint ring
                  Center(
                    child: Joystick(
                      size: 160,
                      onChanged: onChanged,
                      onRelease: onRelease,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Touchpad Panel (right side)
// ---------------------------------------------------------------------------

/// Right-side panel: a full-area relative touchpad with an ABXY overlay.
class _TouchpadPanel extends StatelessWidget {
  const _TouchpadPanel({
    required this.isAPressed,
    required this.isBPressed,
    required this.isXPressed,
    required this.isYPressed,
    required this.onButtonChanged,
    required this.onPanUpdate,
  });

  final bool isAPressed;
  final bool isBPressed;
  final bool isXPressed;
  final bool isYPressed;
  final void Function(String label, {required bool pressed}) onButtonChanged;
  final void Function(DragUpdateDetails) onPanUpdate;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Stack(
      children: [
        // ── Full-area touchpad gesture detector ───────────────────────────
        // HitTestBehavior.translucent lets button taps pass through to
        // the buttons but still registers swipe gestures in the empty area.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanUpdate: onPanUpdate,
            child: const ColoredBox(color: Colors.transparent),
          ),
        ),

        // Zone label
        Positioned(
          top: 14,
          left: 0,
          right: 0,
          child: _ZoneLabel(label: 'LOOK', color: primary),
        ),

        // ABXY diamond cluster — bottom-right
        Positioned(
          bottom: 20,
          right: 28,
          child: _AbxyCluster(
            isAPressed: isAPressed,
            isBPressed: isBPressed,
            isXPressed: isXPressed,
            isYPressed: isYPressed,
            onButtonChanged: onButtonChanged,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// ABXY Diamond Cluster
// ---------------------------------------------------------------------------

/// Four mechanical-style action buttons arranged in a diamond pattern.
///
/// Mirrors the layout of standard controllers (PlayStation / Xbox):
/// - Top:   Y — Attack / Mine  (amber)
/// - Left:  X — Inventory      (blue)
/// - Right: B — Crouch         (red)
/// - Bottom:A — Jump           (green)
class _AbxyCluster extends StatelessWidget {
  const _AbxyCluster({
    required this.isAPressed,
    required this.isBPressed,
    required this.isXPressed,
    required this.isYPressed,
    required this.onButtonChanged,
  });

  final bool isAPressed;
  final bool isBPressed;
  final bool isXPressed;
  final bool isYPressed;
  final void Function(String, {required bool pressed}) onButtonChanged;

  @override
  Widget build(BuildContext context) {
    const double clusterSize = 188;
    const double btnSize = 62;

    return SizedBox(
      width: clusterSize,
      height: clusterSize,
      child: Stack(
        children: [
          // Y — top centre  (Attack / Mine)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Center(
              child: ActionButton(
                label: 'Y',
                color: const Color(0xFFFFC107), // amber
                isPressed: isYPressed,
                size: btnSize,
                onPressed: () => onButtonChanged('Y', pressed: true),
                onReleased: () => onButtonChanged('Y', pressed: false),
              ),
            ),
          ),

          // X — middle left  (Inventory)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: ActionButton(
                label: 'X',
                color: const Color(0xFF42A5F5), // light blue
                isPressed: isXPressed,
                size: btnSize,
                onPressed: () => onButtonChanged('X', pressed: true),
                onReleased: () => onButtonChanged('X', pressed: false),
              ),
            ),
          ),

          // B — middle right  (Crouch / Sneak)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: ActionButton(
                label: 'B',
                color: const Color(0xFFEF5350), // red
                isPressed: isBPressed,
                size: btnSize,
                onPressed: () => onButtonChanged('B', pressed: true),
                onReleased: () => onButtonChanged('B', pressed: false),
              ),
            ),
          ),

          // A — bottom centre  (Jump)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Center(
              child: ActionButton(
                label: 'A',
                color: const Color(0xFF66BB6A), // green
                isPressed: isAPressed,
                size: btnSize,
                onPressed: () => onButtonChanged('A', pressed: true),
                onReleased: () => onButtonChanged('A', pressed: false),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared micro-widgets
// ---------------------------------------------------------------------------

/// Zone header label ('MOVE' / 'LOOK').
class _ZoneLabel extends StatelessWidget {
  const _ZoneLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 3.5,
          fontWeight: FontWeight.w700,
          color: color.withOpacity(0.3),
        ),
      ),
    );
  }
}

/// Subtle directional key-hint letter placed at a given alignment.
class _KeyHint extends StatelessWidget {
  const _KeyHint({required this.letter, required this.alignment});

  final String letter;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Text(
        letter,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: Colors.white.withOpacity(0.11),
        ),
      ),
    );
  }
}
