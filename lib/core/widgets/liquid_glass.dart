import 'dart:ui';

import 'package:flutter/material.dart';

/// A frosted, "liquid glass" surface: blurs whatever is behind it, tints it
/// with a soft translucent gradient and draws a bright specular rim so it
/// reads as a floating pane of glass.
///
/// Used for the floating bottom bar and for the controls that sit on top of
/// the map, so everything that floats over content shares one material.
class LiquidGlass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blur;

  /// Base tint. Light by default; pass a dark color for glass on dark headers.
  final Color tint;

  /// 0–1, how opaque the tint is. Higher = more legible on busy backgrounds.
  final double opacity;
  final bool shadow;

  const LiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.padding,
    this.blur = 22,
    this.tint = Colors.white,
    this.opacity = 0.62,
    this.shadow = true,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  tint.withValues(alpha: (opacity + 0.16).clamp(0.0, 1.0)),
                  tint.withValues(alpha: opacity),
                  tint.withValues(alpha: (opacity - 0.12).clamp(0.0, 1.0)),
                ],
                stops: const [0.0, 0.5, 1.0],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.55),
                width: 1,
              ),
            ),
            child: Stack(
              children: [
                // Specular highlight along the top edge.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: borderRadius,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.center,
                          colors: [
                            Colors.white.withValues(alpha: 0.38),
                            Colors.white.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: padding ?? EdgeInsets.zero,
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A round glass button (used for map controls).
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  final Color? iconColor;
  final Widget? child;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.size = 52,
    this.iconColor,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: LiquidGlass(
          borderRadius: BorderRadius.circular(size / 2),
          opacity: 0.75,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: size,
                height: size,
                child: Center(
                  child:
                      child ??
                      Icon(icon, size: size * 0.46, color: iconColor ?? const Color(0xFF0B1F3A)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
