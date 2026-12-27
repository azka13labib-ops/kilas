import 'package:flutter/material.dart';

/// Semantic color tokens for Sela (charcoal dark default + crisp light mode).
class AppPalette extends ThemeExtension<AppPalette> {
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color interactivePrimary;
  final Color interactiveOnPrimary;
  final Color recordingRed;
  final Color statusAmber;
  final Color statusGreen;

  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.interactivePrimary,
    required this.interactiveOnPrimary,
    required this.recordingRed,
    required this.statusAmber,
    required this.statusGreen,
  });

  static const AppPalette dark = AppPalette(
    background: Color(0xFF0E0F12),
    surface: Color(0xFF16181D),
    surfaceElevated: Color(0xFF1E2128),
    border: Color(0xFF262A33),
    textPrimary: Color(0xFFF2F3F5),
    textSecondary: Color(0xFF8E95A2),
    textMuted: Color(0xFF5F6672),
    interactivePrimary: Color(0xFFF2F3F5),
    interactiveOnPrimary: Color(0xFF0E0F12),
    recordingRed: Color(0xFFE5484D),
    statusAmber: Color(0xFFD97706),
    statusGreen: Color(0xFF22C55E),
  );

  static const AppPalette light = AppPalette(
    background: Color(0xFFF6F7F8),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEEF0F3),
    border: Color(0xFFE3E5EA),
    textPrimary: Color(0xFF111318),
    textSecondary: Color(0xFF5C6370),
    textMuted: Color(0xFF8D94A1),
    interactivePrimary: Color(0xFF111318),
    interactiveOnPrimary: Color(0xFFFFFFFF),
    recordingRed: Color(0xFFE5484D),
    statusAmber: Color(0xFFD97706),
    statusGreen: Color(0xFF22C55E),
  );

  static AppPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<AppPalette>();
    return ext ?? dark;
  }

  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? interactivePrimary,
    Color? interactiveOnPrimary,
    Color? recordingRed,
    Color? statusAmber,
    Color? statusGreen,
  }) {
    return AppPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      interactivePrimary: interactivePrimary ?? this.interactivePrimary,
      interactiveOnPrimary: interactiveOnPrimary ?? this.interactiveOnPrimary,
      recordingRed: recordingRed ?? this.recordingRed,
      statusAmber: statusAmber ?? this.statusAmber,
      statusGreen: statusGreen ?? this.statusGreen,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      interactivePrimary: Color.lerp(interactivePrimary, other.interactivePrimary, t)!,
      interactiveOnPrimary: Color.lerp(interactiveOnPrimary, other.interactiveOnPrimary, t)!,
      recordingRed: Color.lerp(recordingRed, other.recordingRed, t)!,
      statusAmber: Color.lerp(statusAmber, other.statusAmber, t)!,
      statusGreen: Color.lerp(statusGreen, other.statusGreen, t)!,
    );
  }
}
