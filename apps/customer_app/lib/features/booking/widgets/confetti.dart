import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

/// Confetti that falls once over [child] when it first appears. It never takes
/// taps, and is left out when the person asked the device to reduce motion.
class Confetti extends StatefulWidget {
  const Confetti({required this.child, super.key});

  final Widget child;

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fall = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!AbraMotion.isReduced(context)) _fall.forward();
  }

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: <Widget>[
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _fall,
              builder: (context, _) => _fall.isAnimating
                  ? CustomPaint(painter: _ConfettiPainter(_fall.value))
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    ],
  );
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter(this.progress);

  final double progress;

  static const List<Color> _colors = <Color>[
    AbraColors.blue,
    Color(0xFF00C2FF),
    Color(0xFFFFC233),
    Color(0xFFFF5A7A),
    Color(0xFF22C58B),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final fade = progress < 0.75 ? 1.0 : (1 - progress) / 0.25;
    for (var i = 0; i < 90; i++) {
      // A fixed scatter from the piece's number: each keeps its own path.
      double part(double step) => (i * step) % 1;
      final x = part(0.618034) * size.width;
      final delay = part(0.414214) * 0.3;
      final speed = 0.8 + part(0.732051) * 0.7;
      final drift = (part(0.236068) - 0.5) * 80;
      final spin = part(0.302776) * 12;
      final t = ((progress - delay) * speed / 0.7).clamp(0.0, 1.0);
      if (t <= 0) continue;
      canvas
        ..save()
        ..translate(x + drift * t, -12 + (size.height + 24) * t)
        ..rotate(spin * t)
        ..drawRect(
          Rect.fromCenter(center: Offset.zero, width: 8, height: 5),
          Paint()
            ..color = _colors[i % _colors.length].withValues(alpha: fade),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
