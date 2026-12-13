import 'package:flutter/material.dart';
import '../theme.dart';

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final double borderRadius;
  final Color? color;
  final bool blur;

  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.borderRadius = 14,
    this.color,
    this.blur = false,
  });

  @override
  Widget build(BuildContext context) {
    final legacy = AppTheme.isLegacyMode(context);
    final lowRes = AppTheme.isLowResourceMode(context);
    final effectiveRadius = legacy
        ? borderRadius
        : (borderRadius < 18 ? 20.0 : borderRadius);

    final innerContent = Container(
      padding: padding ?? const EdgeInsets.all(12),
      decoration: legacy
          ? BoxDecoration(
              color: color ?? AppTheme.panelCard.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(effectiveRadius),
              border: Border.all(color: AppTheme.line, width: 1),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 16,
                  offset: Offset(0, 4),
                ),
              ],
            )
          : null,
      child: child,
    );

    final wrapped = legacy
        ? innerContent
        : AppTheme.liquidGlassSurface(
            borderRadius: effectiveRadius,
            tint: color,
            enableBlur: blur && !lowRes,
            blurSigma: 12,
            child: innerContent,
          );

    if (onTap != null) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(effectiveRadius),
          child: wrapped,
        ),
      );
    }

    return wrapped;
  }
}
