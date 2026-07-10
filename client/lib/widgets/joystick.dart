import 'package:flutter/material.dart';

/// A high-performance, zero-dependency virtual joystick widget.
///
/// Renders a circular base with a draggable thumb knob. As the user
/// drags, the [onChanged] callback fires with normalised X/Y values
/// in the range [-1.0, 1.0]. When the user lifts their finger the
/// thumb snaps back to centre and [onRelease] fires.
///
/// The joystick is intentionally built from raw [GestureDetector] and
/// [CustomPainter] to avoid any third-party dependency overhead that
/// could introduce latency.
class Joystick extends StatefulWidget {
  /// Diameter of the outer ring in logical pixels.
  final double size;

  /// Called continuously while the thumb is being dragged.
  /// [x] and [y] are normalised to the range [-1.0, 1.0].
  final void Function(double x, double y) onChanged;

  /// Called once when the user lifts their finger.
  final VoidCallback onRelease;

  const Joystick({
    super.key,
    this.size = 160.0,
    required this.onChanged,
    required this.onRelease,
  });

  @override
  State<Joystick> createState() => _JoystickState();
}

class _JoystickState extends State<Joystick>
    with SingleTickerProviderStateMixin {
  /// Current thumb offset from centre (in logical pixels).
  Offset _thumbOffset = Offset.zero;

  /// Whether the user is currently touching the joystick.
  bool _active = false;

  late final AnimationController _returnController;
  late Animation<Offset> _returnAnimation;

  @override
  void initState() {
    super.initState();
    _returnController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    )..addListener(() {
        setState(() {
          _thumbOffset = _returnAnimation.value;
        });
      });
  }

  @override
  void dispose() {
    _returnController.dispose();
    super.dispose();
  }

  /// Maximum distance the thumb can travel from centre.
  double get _maxRadius => widget.size / 2;

  /// Recompute thumb position and fire the callback.
  void _updatePosition(Offset localPosition) {
    final centre = Offset(widget.size / 2, widget.size / 2);
    var delta = localPosition - centre;

    // Clamp to the outer ring radius.
    if (delta.distance > _maxRadius) {
      delta = Offset.fromDirection(delta.direction, _maxRadius);
    }

    setState(() {
      _thumbOffset = delta;
      _active = true;
    });

    widget.onChanged(delta.dx / _maxRadius, delta.dy / _maxRadius);
  }

  void _onPanStart(DragStartDetails details) {
    _returnController.stop();
    _updatePosition(details.localPosition);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    _updatePosition(details.localPosition);
  }

  void _onPanEnd(DragEndDetails details) {
    setState(() => _active = false);

    // Animate the thumb back to centre for a smooth feel.
    _returnAnimation = Tween<Offset>(
      begin: _thumbOffset,
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _returnController,
      curve: Curves.easeOutCubic,
    ));
    _returnController.forward(from: 0);

    widget.onRelease();
  }

  @override
  Widget build(BuildContext context) {
    final thumbRadius = widget.size * 0.2;
    final primaryColor = Theme.of(context).colorScheme.primary;

    return GestureDetector(
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _JoystickBasePainter(
            activeColor: primaryColor,
            isActive: _active,
          ),
          child: Center(
            child: Transform.translate(
              offset: _thumbOffset,
              child: Container(
                width: thumbRadius * 2,
                height: thumbRadius * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      primaryColor.withValues(alpha: _active ? 0.95 : 0.75),
                      primaryColor.withValues(alpha: _active ? 0.6 : 0.4),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: primaryColor.withValues(alpha: _active ? 0.5 : 0.2),
                      blurRadius: _active ? 18 : 8,
                      spreadRadius: _active ? 3 : 1,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the joystick base ring and subtle guide lines.
class _JoystickBasePainter extends CustomPainter {
  final Color activeColor;
  final bool isActive;

  _JoystickBasePainter({
    required this.activeColor,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Outer ring
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = isActive
          ? activeColor.withValues(alpha: 0.5)
          : Colors.white.withValues(alpha: 0.15);
    canvas.drawCircle(centre, radius - 1, ringPaint);

    // Subtle fill
    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = Colors.white.withValues(alpha: isActive ? 0.06 : 0.03);
    canvas.drawCircle(centre, radius - 2, fillPaint);

    // Cross-hair guides
    final guidePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5
      ..color = Colors.white.withValues(alpha: 0.06);

    canvas.drawLine(
      Offset(centre.dx, centre.dy - radius * 0.4),
      Offset(centre.dx, centre.dy + radius * 0.4),
      guidePaint,
    );
    canvas.drawLine(
      Offset(centre.dx - radius * 0.4, centre.dy),
      Offset(centre.dx + radius * 0.4, centre.dy),
      guidePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _JoystickBasePainter old) =>
      old.isActive != isActive;
}
