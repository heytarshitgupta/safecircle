import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Theme Mode Riverpod Provider (Riverpod 3 Notifier)
// ---------------------------------------------------------------------------
final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _loadTheme();
    return ThemeMode.light;
  }

  Future<void> _loadTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isDark = prefs.getBool('is_dark_theme') ?? false;
      state = isDark ? ThemeMode.dark : ThemeMode.light;
    } catch (_) {}
  }

  Future<void> toggleTheme(bool isDark) async {
    state = isDark ? ThemeMode.dark : ThemeMode.light;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_dark_theme', isDark);
    } catch (_) {}
  }
}

// ---------------------------------------------------------------------------
// AppTheme: Dual Executive Light & Midnight Slate Dark System
// ---------------------------------------------------------------------------
class AppTheme {
  // Light Palette Tokens
  static const Color canvasLight = Color(0xFFF8F9FA);      // Off-white porcelain page canvas
  static const Color surfaceWhite = Color(0xFFFFFFFF);     // Pure elevated card & surface
  static const Color surfaceSubtleLight = Color(0xFFF1F5F9); // Subtle soft gray container fill
  static const Color borderLight = Color(0xFFE5E7EB);      // Delicate clean card border
  static const Color borderSubtleLight = Color(0xFFF3F4F6); // Very soft separator border
  static const Color textPrimaryLight = Color(0xFF111827);  // Deep Slate 900
  static const Color textSecondaryLight = Color(0xFF6B7280);// Slate 500
  static const Color textMutedLight = Color(0xFF9CA3AF);    // Slate 400

  // Dark Palette Tokens
  static const Color canvasDark = Color(0xFF0F172A);       // Deep Midnight Slate 900
  static const Color surfaceDarkReal = Color(0xFF1E293B);   // Slate 800 Card
  static const Color surfaceSubtleDark = Color(0xFF334155); // Slate 700 Elevated container
  static const Color borderDark = Color(0xFF334155);       // Slate 700 Border
  static const Color borderSubtleDark = Color(0xFF1E293B);
  static const Color textPrimaryDark = Color(0xFFF8FAFC);   // Slate 50
  static const Color textSecondaryDark = Color(0xFF94A3B8); // Slate 400
  static const Color textMutedDark = Color(0xFF64748B);     // Slate 500

  // Semantic Accents (Shared across both themes)
  static const Color emergencyRed = Color(0xFFEF4444);     // Crisp Coral Red (SOS / Primary Alert)
  static const Color emergencyRedGlow = Color(0xFFDC2626); // Glow layer
  static const Color emergencyRedLight = Color(0xFFFEF2F2);// Soft pastel red background
  static const Color emergencyRedBorder = Color(0xFFFECACA);// Soft pastel red border
  
  static const Color safeGreen = Color(0xFF10B981);        // Emerald Safe State (Guard Armed, I'm Safe)
  static const Color safeGreenLight = Color(0xFFECFDF5);   // Soft pastel green background
  static const Color safeGreenBorder = Color(0xFFA7F3D0);  // Soft pastel green border
  
  static const Color accentBlue = Color(0xFF2563EB);       // Clean Cobalt Blue (Copy, Share, Navigate)
  static const Color accentBlueLight = Color(0xFFEFF6FF);  // Soft pastel blue background
  static const Color accentBlueBorder = Color(0xFFBFDBFE); // Soft pastel blue border
  
  static const Color warningAmber = Color(0xFFF59E0B);     // Warning Amber
  static const Color warningAmberLight = Color(0xFFFFFBEB);// Soft amber background

  // Backward-compatibility aliases
  static const Color textPrimary = textPrimaryLight;
  static const Color textSecondary = textSecondaryLight;
  static const Color textMuted = textMutedLight;
  static const Color primaryDark = canvasLight;
  static const Color surfaceDark = surfaceWhite;
  static const Color surfaceElevated = surfaceWhite;
  static const Color surfaceHighlight = surfaceSubtleLight;
  static const Color surfaceSubtle = surfaceSubtleLight;
  static const Color cardBorder = borderLight;
  static const Color cardBorderSubtle = borderSubtleLight;
  static const Color borderSubtle = borderSubtleLight;
  static const Color accentLime = safeGreen;
  static const Color accentCyan = accentBlue;

  // Dynamic Context Helpers
  static bool isDark(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark;
  }

  static Color getCanvasColor(BuildContext context) {
    return isDark(context) ? canvasDark : canvasLight;
  }

  static Color getSurfaceColor(BuildContext context) {
    return isDark(context) ? surfaceDarkReal : surfaceWhite;
  }

  static Color getSubtleSurfaceColor(BuildContext context) {
    return isDark(context) ? surfaceSubtleDark : surfaceSubtleLight;
  }

  static Color getBorderColor(BuildContext context) {
    return isDark(context) ? borderDark : borderLight;
  }

  static Color getTextPrimary(BuildContext context) {
    return isDark(context) ? textPrimaryDark : textPrimaryLight;
  }

  static Color getTextSecondary(BuildContext context) {
    return isDark(context) ? textSecondaryDark : textSecondaryLight;
  }

  static Color getTextMuted(BuildContext context) {
    return isDark(context) ? textMutedDark : textMutedLight;
  }

  static Color getCardShadowColor(BuildContext context) {
    return isDark(context)
        ? Colors.black.withValues(alpha: 0.25)
        : Colors.black.withValues(alpha: 0.04);
  }

  // ---------------------------------------------------------------------------
  // Light Theme
  // ---------------------------------------------------------------------------
  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: canvasLight,
      primaryColor: emergencyRed,
      colorScheme: const ColorScheme.light(
        primary: emergencyRed,
        secondary: accentBlue,
        surface: surfaceWhite,
        error: emergencyRed,
        onSurface: textPrimaryLight,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvasLight,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: textPrimaryLight,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(color: textPrimaryLight),
      ),
      cardTheme: CardThemeData(
        color: surfaceWhite,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: borderLight, width: 1.0),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: emergencyRed,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surfaceWhite,
        selectedItemColor: emergencyRed,
        unselectedItemColor: textMutedLight,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: borderLight, width: 1.0),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dark Theme
  // ---------------------------------------------------------------------------
  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: canvasDark,
      primaryColor: emergencyRed,
      colorScheme: const ColorScheme.dark(
        primary: emergencyRed,
        secondary: accentBlue,
        surface: surfaceDarkReal,
        error: emergencyRed,
        onSurface: textPrimaryDark,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvasDark,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: textPrimaryDark,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(color: textPrimaryDark),
      ),
      cardTheme: CardThemeData(
        color: surfaceDarkReal,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: borderDark, width: 1.0),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: emergencyRed,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surfaceDarkReal,
        selectedItemColor: emergencyRed,
        unselectedItemColor: textMutedDark,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceDarkReal,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: borderDark, width: 1.0),
        ),
      ),
    );
  }
}
