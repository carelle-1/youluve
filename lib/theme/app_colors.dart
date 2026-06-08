import 'package:flutter/material.dart';

import '../services/theme_service.dart';

class AppColors {
  // Fallback palette (pink)
  static const Color fallbackPrimary = Color(0xFFE91E63);
  static const Color fallbackPrimaryDark = Color(0xFFC2185B);
  static const Color fallbackPrimaryDarker = Color(0xFF9C27B0);
  static const Color fallbackBg = Color(0xFFFCE4EC);
  static const Color fallbackBgLight = Color(0xFFFFFFFF);
  static const Color fallbackBgAlt = Color(0xFFF8BBD9);
  static const Color fallbackAccent = Color(0xFFFF4081);
  static const Color onPrimary = Colors.white;
  static const Color onPrimaryMuted = Color(0xE6FFFFFF);

  // Dynamic theme colors (male => blue dominant)
  static Color get primary =>
      ThemeService.themeNotifier.value.colorScheme.primary;

  static Color get primaryDark =>
      ThemeService.themeNotifier.value.colorScheme.primaryContainer;

  static Color get primaryDarker =>
      ThemeService.themeNotifier.value.colorScheme.secondary;

  static Color get bg => ThemeService.themeNotifier.value.scaffoldBackgroundColor;

  static Color get bgLight =>
      ThemeService.themeNotifier.value.colorScheme.surface;

  static Color get bgAlt =>
      ThemeService.themeNotifier.value.colorScheme.surfaceVariant;

  static Color get accent =>
      ThemeService.themeNotifier.value.colorScheme.tertiary;

  // Backward-compatible aliases
  static Color get dynamicPrimary => primary;
  static Color get dynamicPrimaryDark => primaryDark;
  static Color get dynamicPrimaryDarker => primaryDarker;
  static Color get dynamicBg => bg;
  static Color get dynamicBgLight => bgLight;
  static Color get dynamicBgAlt => bgAlt;
  static Color get dynamicAccent => accent;
}
