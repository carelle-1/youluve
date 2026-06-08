import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeService {
  static const String _genderKey = 'user_gender';

  static String? _normalizeGender(String? value) {
    if (value == null) return null;
    final v = value.toLowerCase().trim();
    if (v.isEmpty) return null;
    if (v.startsWith('m') || v.contains('homme') || v.contains('mascul')) {
      return 'male';
    }
    if (v.startsWith('f') || v.startsWith('w') || v.contains('femme')) {
      return 'female';
    }
    return v;
  }

  static ThemeData _buildTheme(String? gender) {
    final normalized = _normalizeGender(gender);
    final isMale = normalized == 'male';
    final primary = isMale ? const Color(0xFF1565C0) : const Color(0xFFD81B60);
    final primaryDark = isMale ? const Color(0xFF0D47A1) : const Color(0xFFAD1457);
    final background = isMale ? const Color(0xFFF4F8FF) : const Color(0xFFFFF4F8);
    final surface = Colors.white;
    final surfaceAlt = isMale ? const Color(0xFFEAF2FF) : const Color(0xFFFFEAF2);

    final scheme = ColorScheme.light(
      primary: primary,
      onPrimary: Colors.white,
      secondary: primaryDark,
      onSecondary: Colors.white,
      surface: surface,
      onSurface: const Color(0xFF1A1A1A),
      background: background,
      onBackground: const Color(0xFF1A1A1A),
      error: const Color(0xFFB3261E),
      onError: Colors.white,
    );

    return ThemeData(
      colorScheme: scheme,
      primaryColor: primary,
      scaffoldBackgroundColor: background,
      useMaterial3: true,
      appBarTheme: AppBarTheme(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
          iconColor: Colors.white,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
          iconColor: Colors.white,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: Colors.white,
        unselectedItemColor: Colors.white70,
        selectedIconTheme: const IconThemeData(color: Colors.white),
        unselectedIconTheme: const IconThemeData(color: Colors.white70),
      ),
      navigationBarTheme: NavigationBarThemeData(
        labelTextStyle: MaterialStateProperty.resolveWith((states) {
          final selected = states.contains(MaterialState.selected);
          return TextStyle(
            color: selected ? Colors.white : Colors.white70,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        iconTheme: MaterialStateProperty.resolveWith((states) {
          final selected = states.contains(MaterialState.selected);
          return IconThemeData(color: selected ? Colors.white : Colors.white70);
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
      ),
      cardColor: surface,
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: Color(0xFF1A1A1A)),
        bodyMedium: TextStyle(color: Color(0xFF1A1A1A)),
        bodySmall: TextStyle(color: Color(0xFF1A1A1A)),
        titleLarge: TextStyle(color: Color(0xFF111111), fontWeight: FontWeight.w700),
        titleMedium: TextStyle(color: Color(0xFF111111), fontWeight: FontWeight.w600),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceAlt,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary.withOpacity(0.25)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary.withOpacity(0.2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFF666666)),
        labelStyle: TextStyle(color: primaryDark),
      ),
      fontFamily: 'Montserrat',
      fontFamilyFallback: [
        'Noto Color Emoji',
        'Apple Color Emoji',
        'Segoe UI Emoji',
        'Segoe UI Symbol',
      ],
    );
  }

  static final ValueNotifier<ThemeData> themeNotifier =
      ValueNotifier(_buildTheme(null));

  static Future<void> loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final gender = prefs.getString(_genderKey);
    themeNotifier.value = _buildTheme(gender);
  }

  static Future<void> setGender(String? gender) async {
    final prefs = await SharedPreferences.getInstance();
    if (gender == null || gender.isEmpty) {
      await prefs.remove(_genderKey);
    } else {
      await prefs.setString(_genderKey, gender);
    }
    themeNotifier.value = _buildTheme(gender);
  }
}
