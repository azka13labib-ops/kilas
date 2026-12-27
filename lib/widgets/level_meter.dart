import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Calm horizontal thin bar audio level meter.
/// Freezes flat when inactive or when the app is paused.
class LevelMeter extends StatelessWidget {
  final double level; // 0.0 to 1.0
  final bool active;

  const LevelMeter({
    super.key,
    required this.level,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final clamped = active ? level.clamp(0.0, 1.0) : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final activeWidth = maxWidth * clamped;
        return Container(
          height: 6,
          width: double.infinity,
          decoration: BoxDecoration(
            color: p.surfaceElevated,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: p.border, width: 1),
          ),
          alignment: Alignment.centerLeft,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            height: 6,
            width: active ? (activeWidth < 6 && clamped > 0.02 ? 6 : activeWidth) : 0,
            decoration: BoxDecoration(
              color: active ? p.interactivePrimary : p.textMuted,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        );
      },
    );
  }
}
