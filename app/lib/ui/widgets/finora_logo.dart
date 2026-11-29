import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Renders the Finora crystalline emblem using pure vector SVG (`assets/images/logo.svg`)
/// so it stays 100% razor-sharp at every DPI (phone, tablet, 1080p & 4K TV).
class FinoraLogo extends StatelessWidget {
  const FinoraLogo({
    super.key,
    this.size = 40,
    this.glowColor,
    this.glowRadius = 0,
  });

  final double size;
  final Color? glowColor;
  final double glowRadius;

  @override
  Widget build(BuildContext context) {
    Widget child = SizedBox(
      width: size,
      height: size,
      child: SvgPicture.asset(
        'assets/images/logo.svg',
        width: size,
        height: size,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => Image.asset(
          'assets/images/logo.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      ),
    );

    if (glowColor != null && glowRadius > 0) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: glowColor!,
              blurRadius: glowRadius,
              spreadRadius: glowRadius * 0.08,
            ),
          ],
        ),
        child: child,
      );
    }

    return child;
  }
}
