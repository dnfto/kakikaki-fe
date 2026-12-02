import 'package:kakikaki/core/extension/extension.dart';
import 'package:flutter/material.dart';

class CommonFloatingActionButton extends StatelessWidget {
  const CommonFloatingActionButton({
    super.key,
    this.onPressed,
    this.icon = Icons.add,
    this.tooltip,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: FloatingActionButton(
        heroTag: null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
        backgroundColor: context.palette.primary,
        foregroundColor: context.palette.surface,
        onPressed: onPressed,
        tooltip: tooltip,
        child: Icon(icon, size: 24),
      ),
    );
  }

  static const String heroTag = 'CommonFloatingActionButtonHeroTag';
}
