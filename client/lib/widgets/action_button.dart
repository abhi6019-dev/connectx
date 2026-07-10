import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A single action button styled as a physical Xbox face button.
///
/// Displays a circular button with label text, a coloured ring, and
/// configurable glow on press. Uses [GestureDetector] for immediate
/// tap-down / tap-up callbacks (no debounce delay for minimum latency).
class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.color,
    required this.isPressed,
    this.size = 62.0,
    required this.onPressed,
    required this.onReleased,
  });

  /// The label shown inside the button (e.g. 'A', 'B', 'X', 'Y').
  final String label;

  /// The accent colour used for the ring, glow, and label.
  final Color color;

  /// Whether the button is currently pressed.
  final bool isPressed;

  /// Diameter of the button in logical pixels.
  final double size;

  /// Called when the user touches the button.
  final VoidCallback onPressed;

  /// Called when the user lifts their finger or the tap is cancelled.
  final VoidCallback onReleased;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown:   (_) { HapticFeedback.lightImpact(); onPressed(); },
      onTapUp:     (_) => onReleased(),
      onTapCancel: onReleased,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        width:  size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isPressed
              ? color.withValues(alpha: 0.3)
              : const Color(0xFF1A1A2E),
          border: Border.all(
            color: isPressed ? color : color.withValues(alpha: 0.45),
            width: isPressed ? 2.5 : 1.8,
          ),
          boxShadow: isPressed
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.55),
                    blurRadius: 20,
                    spreadRadius: 2,
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: size * 0.38,
              fontWeight: FontWeight.w800,
              color: isPressed ? Colors.white : color.withValues(alpha: 0.88),
              letterSpacing: 0.5,
              shadows: isPressed
                  ? [Shadow(color: color.withValues(alpha: 0.7), blurRadius: 6)]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
