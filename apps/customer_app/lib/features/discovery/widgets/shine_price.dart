import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

/// The fare as a small pill with a light that sweeps across it a few times.
/// It shows only the real fare. Still when motion is reduced.
class ShinePrice extends StatefulWidget {
  const ShinePrice(this.label, {super.key});

  final String label;

  @override
  State<ShinePrice> createState() => _ShinePriceState();
}

class _ShinePriceState extends State<ShinePrice>
    with SingleTickerProviderStateMixin {
  // Four sweeps and then still: nothing keeps drawing on a long list.
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!AbraMotion.isReduced(context)) _shine.forward();
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(99),
    child: DecoratedBox(
      decoration: const BoxDecoration(gradient: AbraGradients.brand),
      child: AnimatedBuilder(
        animation: _shine,
        builder: (context, child) {
          // The light crosses in the first half of each sweep.
          final x = (_shine.value * 4 % 1) * 8 - 2;
          return DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(x - 0.6, -1),
                end: Alignment(x + 0.6, 1),
                colors: <Color>[
                  AbraColors.white.withValues(alpha: 0),
                  AbraColors.white.withValues(alpha: _shine.isAnimating ? 0.55 : 0),
                  AbraColors.white.withValues(alpha: 0),
                ],
              ),
            ),
            child: child,
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AbraSpacing.md,
            vertical: AbraSpacing.xs + 2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.local_offer_rounded, size: 14, color: AbraColors.white),
              const SizedBox(width: AbraSpacing.xs),
              Flexible(
                child: Text(
                  widget.label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: AbraColors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
