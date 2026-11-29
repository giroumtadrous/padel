import 'package:flutter/material.dart';

/// A filled, round icon button. The app theme is Material 2, where
/// `IconButton.filled` ignores its background colour (leaving e.g. a white
/// icon on a white card), so use this instead.
class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;
  final String? tooltip;
  final double iconSize;

  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.background,
    this.foreground = Colors.white,
    this.tooltip,
    this.iconSize = 22,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: iconSize, color: foreground),
      ),
    );
  }
}
