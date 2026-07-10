import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// An 8-directional D-pad widget that mimics the layout of a real gamepad.
///
/// The D-pad renders a cross-shaped hit area split into directional sectors.
/// As the user drags within the cross, the active direction(s) are detected
/// using angle thresholds and the [onChanged] callback fires with the current
/// directional state.  Diagonal combinations (e.g. up+right) are supported.
///
/// The [onChanged] callback provides four booleans: up, down, left, right.
/// When the user lifts their finger, [onChanged] fires with all false.
class DPadWidget extends StatefulWidget {
  const DPadWidget({
    super.key,
    required this.onChanged,
    this.size = 120.0,
    this.color,
  });

  /// Called whenever directional state changes.
  final void Function(bool up, bool down, bool left, bool right) onChanged;

  /// Overall size of the bounding square containing the cross.
  final double size;

  /// Accent color for the active segments (defaults to primary theme color).
  final Color? color;

  @override
  State<DPadWidget> createState() => _DPadWidgetState();
}

class _DPadWidgetState extends State<DPadWidget> {
  bool _up    = false;
  bool _down  = false;
  bool _left  = false;
  bool _right = false;

  void _update(Offset local) {
    final centre   = Offset(widget.size / 2, widget.size / 2);
    final delta    = local - centre;
    final deadzone = widget.size * 0.12; // 12% dead zone at centre

    if (delta.distance < deadzone) {
      _release();
      return;
    }

    // Use angle thresholds: 45° per sector, ±22.5° overlap for diagonals
    final angle = delta.direction; // radians, −π to +π
    const pi    = 3.141592653589793;

    // Map angle to directional bits
    // Right  = 0      (angle near 0)
    // Down   = π/2    (angle near +π/2)
    // Left   = ±π     (angle near ±π)
    // Up     = −π/2   (angle near −π/2)

    bool up    = false;
    bool down  = false;
    bool left  = false;
    bool right = false;

    final absAngle = angle.abs();

    // Horizontal component
    if (absAngle < 3 * pi / 4) right = delta.dx > 0;
    if (absAngle < 3 * pi / 4) left  = delta.dx < 0 && !right;

    // Vertical component
    if (absAngle > pi / 4) down = delta.dy > 0;
    if (absAngle > pi / 4) up   = delta.dy < 0 && !down;

    // Resolve to clean cardinal/diagonal
    final changed = up != _up || down != _down || left != _left || right != _right;

    if (changed) {
      if (up || down || left || right) {
        HapticFeedback.selectionClick();
      }
      setState(() {
        _up    = up;
        _down  = down;
        _left  = left;
        _right = right;
      });
      widget.onChanged(_up, _down, _left, _right);
    }
  }

  void _release() {
    if (!_up && !_down && !_left && !_right) return;
    setState(() {
      _up = _down = _left = _right = false;
    });
    widget.onChanged(false, false, false, false);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.color ?? Theme.of(context).colorScheme.primary;

    return GestureDetector(
      onPanStart:  (d) => _update(d.localPosition),
      onPanUpdate: (d) => _update(d.localPosition),
      onPanEnd:    (_) => _release(),
      onPanCancel: _release,
      child: SizedBox(
        width:  widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _DPadPainter(
            up:    _up,
            down:  _down,
            left:  _left,
            right: _right,
            accent: accent,
          ),
        ),
      ),
    );
  }
}

/// Draws the cross-shaped D-pad with pressed segment highlighting.
class _DPadPainter extends CustomPainter {
  const _DPadPainter({
    required this.up,
    required this.down,
    required this.left,
    required this.right,
    required this.accent,
  });

  final bool up, down, left, right;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Cross arm dimensions: each arm is 1/3 of the overall size
    final armW = w / 3;
    final armH = h / 3;

    // Helper to build and draw a rounded-rect arm
    void drawArm(Rect rect, bool active) {
      final rRect = RRect.fromRectAndRadius(rect, const Radius.circular(6));

      // Shadow base
      canvas.drawRRect(
        rRect,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 4),
      );

      // Body
      canvas.drawRRect(
        rRect,
        Paint()
          ..color = active
              ? accent.withValues(alpha: 0.85)
              : const Color(0xFF1E1E2E),
      );

      // Border
      canvas.drawRRect(
        rRect,
        Paint()
          ..color = active ? accent : accent.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 2.0 : 1.0,
      );

      // Glow on active
      if (active) {
        canvas.drawRRect(
          rRect,
          Paint()
            ..color = accent.withValues(alpha: 0.3)
            ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 10),
        );
      }
    }

    // Draw the four arms of the cross
    drawArm(Rect.fromLTWH(armW, 0,     armW, armH), up);    // Up
    drawArm(Rect.fromLTWH(armW, 2*armH, armW, armH), down); // Down
    drawArm(Rect.fromLTWH(0,    armH,   armW, armH), left); // Left
    drawArm(Rect.fromLTWH(2*armW, armH, armW, armH), right);// Right

    // Centre square
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(armW, armH, armW, armH),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFF1E1E2E),
    );

    // Directional arrow hints
    _drawArrows(canvas, size, armW, armH);
  }

  void _drawArrows(Canvas canvas, Size size, double armW, double armH) {
    final arrowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.2)
      ..style = PaintingStyle.fill;

    // Up arrow
    final upCX = size.width / 2;
    final upCY = armH / 2;
    _drawTriangle(canvas, Offset(upCX, upCY - 6), Offset(upCX - 6, upCY + 3), Offset(upCX + 6, upCY + 3), arrowPaint);

    // Down arrow
    final dnCX = size.width / 2;
    final dnCY = size.height - armH / 2;
    _drawTriangle(canvas, Offset(dnCX, dnCY + 6), Offset(dnCX - 6, dnCY - 3), Offset(dnCX + 6, dnCY - 3), arrowPaint);

    // Left arrow
    final lCX = armW / 2;
    final lCY = size.height / 2;
    _drawTriangle(canvas, Offset(lCX - 6, lCY), Offset(lCX + 3, lCY - 6), Offset(lCX + 3, lCY + 6), arrowPaint);

    // Right arrow
    final rCX = size.width - armW / 2;
    final rCY = size.height / 2;
    _drawTriangle(canvas, Offset(rCX + 6, rCY), Offset(rCX - 3, rCY - 6), Offset(rCX - 3, rCY + 6), arrowPaint);
  }

  void _drawTriangle(Canvas canvas, Offset a, Offset b, Offset c, Paint paint) {
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _DPadPainter old) =>
      old.up != up || old.down != down ||
      old.left != left || old.right != right ||
      old.accent != accent;
}
