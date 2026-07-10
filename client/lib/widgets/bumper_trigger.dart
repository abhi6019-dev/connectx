import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ---------------------------------------------------------------------------
// Bumper Button (LB / RB)
// ---------------------------------------------------------------------------

/// A shoulder bumper button (LB or RB) styled as a wide flat pill.
///
/// Fires [onPressed] on touch-down and [onReleased] on touch-up/cancel,
/// with no debounce delay for minimum latency.
class BumperButton extends StatelessWidget {
  const BumperButton({
    super.key,
    required this.label,
    required this.isPressed,
    required this.onPressed,
    required this.onReleased,
    this.width  = 80.0,
    this.height = 32.0,
    this.color,
  });

  final String label;
  final bool isPressed;
  final VoidCallback onPressed;
  final VoidCallback onReleased;
  final double width;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? Theme.of(context).colorScheme.primary;

    return GestureDetector(
      onTapDown:   (_) { HapticFeedback.lightImpact(); onPressed(); },
      onTapUp:     (_) => onReleased(),
      onTapCancel: onReleased,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        width:  width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(height / 2),
          color: isPressed
              ? accent.withValues(alpha: 0.8)
              : const Color(0xFF1A1A2E),
          border: Border.all(
            color: isPressed ? accent : accent.withValues(alpha: 0.3),
            width: isPressed ? 2.0 : 1.2,
          ),
          boxShadow: isPressed
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.5),
                    blurRadius: 14,
                    spreadRadius: 1,
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: isPressed ? Colors.white : accent.withValues(alpha: 0.7),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Trigger Button (LT / RT)
// ---------------------------------------------------------------------------

/// An analogue-style trigger button (LT or RT).
///
/// Renders as a tall rounded rectangle that visually fills from bottom to top
/// based on [value] (0.0–1.0).  On touch-down it snaps to 1.0; on release it
/// returns to 0.0.  A vertical drag gesture allows analogue control — drag
/// down to increase the value from 0.0 (top) to 1.0 (bottom).
class TriggerButton extends StatefulWidget {
  const TriggerButton({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.width  = 52.0,
    this.height = 48.0,
    this.color,
  });

  final String label;

  /// Current trigger value in [0.0, 1.0].
  final double value;

  /// Called with a new value in [0.0, 1.0] when the user drags.
  final void Function(double value) onChanged;

  final double width;
  final double height;
  final Color? color;

  @override
  State<TriggerButton> createState() => _TriggerButtonState();
}

class _TriggerButtonState extends State<TriggerButton> {
  double? _dragStartY;

  void _onPanStart(DragStartDetails d) {
    _dragStartY = d.localPosition.dy;
    HapticFeedback.lightImpact();
    widget.onChanged(1.0);
  }

  void _onPanUpdate(DragUpdateDetails d) {
    if (_dragStartY == null) return;
    // Map vertical position to 0-1 (top = 0, bottom = 1)
    final fraction = (d.localPosition.dy / widget.height).clamp(0.0, 1.0);
    widget.onChanged(fraction);
  }

  void _onPanEnd(DragEndDetails _) {
    _dragStartY = null;
    widget.onChanged(0.0);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.color ?? Theme.of(context).colorScheme.primary;
    final v      = widget.value;
    final active = v > 0.01;

    return GestureDetector(
      onPanStart:  _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd:    _onPanEnd,
      onPanCancel: () => widget.onChanged(0.0),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        width:  widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: const Color(0xFF12121F),
          border: Border.all(
            color: active ? accent : accent.withValues(alpha: 0.25),
            width: active ? 2.0 : 1.0,
          ),
          boxShadow: active
              ? [BoxShadow(color: accent.withValues(alpha: 0.4), blurRadius: 12)]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              // Fill bar
              FractionallySizedBox(
                heightFactor: v,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        accent.withValues(alpha: 0.4),
                        accent.withValues(alpha: 0.8),
                      ],
                    ),
                  ),
                ),
              ),
              // Label
              Center(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                    color: active
                        ? Colors.white
                        : accent.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small center button (View / Menu / Guide)
// ---------------------------------------------------------------------------

/// A small circular center-cluster button (View, Guide, Menu).
class CenterButton extends StatelessWidget {
  const CenterButton({
    super.key,
    required this.icon,
    required this.label,
    required this.isPressed,
    required this.onPressed,
    required this.onReleased,
    this.size = 36.0,
  });

  final IconData icon;
  final String label;
  final bool isPressed;
  final VoidCallback onPressed;
  final VoidCallback onReleased;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return GestureDetector(
      onTapDown:   (_) { HapticFeedback.lightImpact(); onPressed(); },
      onTapUp:     (_) => onReleased(),
      onTapCancel: onReleased,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        width:  size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isPressed ? accent.withValues(alpha: 0.7) : const Color(0xFF1A1A2E),
          border: Border.all(
            color: isPressed ? accent : accent.withValues(alpha: 0.3),
            width: 1.5,
          ),
          boxShadow: isPressed
              ? [BoxShadow(color: accent.withValues(alpha: 0.4), blurRadius: 10)]
              : null,
        ),
        child: Icon(icon, size: size * 0.45, color: isPressed ? Colors.white : accent.withValues(alpha: 0.6)),
      ),
    );
  }
}
