import 'package:flutter/material.dart';

/// A single action button with a mechanical press feel.
///
/// Displays a circular button with label text, a coloured ring, and
/// configurable glow on press. Uses [GestureDetector] for immediate
/// tap-down / tap-up callbacks (no debounce delay).
class ActionButton extends StatelessWidget {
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

  const ActionButton({
    super.key,
    required this.label,
    required this.color,
    required this.isPressed,
    this.size = 62,
    required this.onPressed,
    required this.onReleased,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => onPressed(),
      onTapUp: (_) => onReleased(),
      onTapCancel: onReleased,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isPressed
              ? color.withOpacity(0.25)
              : Colors.white.withOpacity(0.04),
          border: Border.all(
            color: isPressed ? color : color.withOpacity(0.4),
            width: isPressed ? 2.5 : 1.5,
          ),
          boxShadow: isPressed
              ? [
                  BoxShadow(
                    color: color.withOpacity(0.45),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: size * 0.36,
              fontWeight: FontWeight.w800,
              color: isPressed ? Colors.white : color.withOpacity(0.85),
              letterSpacing: 1,
            ),
          ),
        ),
      ),
    );
  }
}
