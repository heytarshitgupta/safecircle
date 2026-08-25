import 'package:flutter/material.dart';

class AppTheme {
  // Brand Palette
  static const Color primaryDark = Color(0xFF0F172A); // Deep Slate
  static const Color surfaceDark = Color(0xFF1E293B); // Dark Surface Card
  static const Color cardDark = Color(0xFF334155); // Card Border/Background
  
  static const Color emergencyRed = Color(0xFFEF4444); // Vibrant Red SOS Accent
  static const Color emergencyRedGlow = Color(0xFFDC2626);
  static const Color safeGreen = Color(0xFF10B981); // Emerald Safe State Accent
  static const Color warningAmber = Color(0xFFAF5900); // Warning Accent

  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);

  static ThemeData get darkTheme {
    return ThemeData.dark().copyWith(
      scaffoldBackgroundColor: primaryDark,
      primaryColor: emergencyRed,
      colorScheme: const ColorScheme.dark(
        primary: emergencyRed,
        secondary: safeGreen,
        surface: surfaceDark,
        error: emergencyRed,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: primaryDark,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
        iconTheme: IconThemeData(color: textPrimary),
      ),
      cardTheme: CardThemeData(
        color: surfaceDark,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF334155), width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: emergencyRed,
          foregroundColor: textPrimary,
          elevation: 2,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surfaceDark,
        selectedItemColor: emergencyRed,
        unselectedItemColor: textSecondary,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
    );
  }
}
