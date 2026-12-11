import 'package:flutter/material.dart';

class AppTheme {
  // Stitch Fluent Design System Palette (Synced 1:1 with globals.css)
  static const Color primary = Color(0xFF004AC6);
  static const Color primaryContainer = Color(0xFF2563EB);
  static const Color primaryFixed = Color(0xFFDBE1FF);
  static const Color onPrimaryFixed = Color(0xFF00174B);

  static const Color background = Color(0xFFFAF8FF);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceLow = Color(0xFFF2F3FF);
  static const Color surfaceContainer = Color(0xFFEAEDFF);
  static const Color surfaceHigh = Color(0xFFE2E7FF);
  static const Color surfaceAlt = surfaceLow; // Backwards-compat alias

  static const Color secondary = Color(0xFF505F76);
  static const Color secondaryContainer = Color(0xFFD0E1FB);
  static const Color onSecondaryContainer = Color(0xFF54647A);
  static const Color secondaryFixed = Color(0xFFD3E4FE);
  static const Color onSecondaryFixed = Color(0xFF0B1C30);

  static const Color tertiary = Color(0xFF943700);
  static const Color tertiaryContainer = Color(0xFFBC4800);
  static const Color tertiaryFixed = Color(0xFFFFDBCD);

  // Kept for warm callout chips while keeping Stitch identity
  static const Color accentGold = Color(0xFF943700);
  static const Color accentGoldLight = Color(0xFFFFDBCD);

  static const Color outline = Color(0xFF737686);
  static const Color outlineVariant = Color(0xFFC3C6D7);
  static const Color border = Color(0x4DC3C6D7); // ~30% opacity
  static const Color borderStrong = Color(0xFFC3C6D7);

  static const Color textPrimary = Color(0xFF131B2E);
  static const Color textSecondary = Color(0xFF434655);
  static const Color textMuted = Color(0xFF737686);

  // Status & Channel Colors
  static const Color cleanGreen = Color(0xFF10B981);
  static const Color cleanGreenLight = Color(0xFFECFDF5);

  static const Color dirtyAmber = Color(0xFFF59E0B);
  static const Color dirtyAmberLight = Color(0xFFFFFBEB);

  static const Color occupiedBlue = Color(0xFF2563EB);
  static const Color occupiedBlueLight = Color(0xFFEAEDFF);

  static const Color errorRed = Color(0xFFBA1A1A);
  static const Color errorRedLight = Color(0xFFFFDAD6);

  static const Color channelBooking = Color(0xFF2563EB);
  static const Color channelAirbnb = Color(0xFFBC4800);
  static const Color channelAgoda = Color(0xFF0EA5E9);
  static const Color channelExpedia = Color(0xFFF59E0B);
  static const Color channelTreebo = Color(0xFF10B981);
  static const Color channelDirect = Color(0xFF505F76);

  // Statutory Hospitality GST Config (5% = CGST 2.5% + SGST 2.5%)
  static const double gstRate = 0.05;
  static const int gstPercent = 5;
  static const double cgstPercent = 2.5;
  static const double sgstPercent = 2.5;
  static const double netRatio = 0.95;
  static const double grossMultiplier = 1.05;

  static ThemeData get theme {
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Roboto',
      scaffoldBackgroundColor: background,
      primaryColor: primary,
      colorScheme: const ColorScheme.light(
        primary: primary,
        primaryContainer: primaryContainer,
        secondary: secondary,
        secondaryContainer: secondaryContainer,
        tertiary: tertiary,
        surface: surface,
        error: errorRed,
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(fontFamily: 'Roboto', fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: textPrimary),
        headlineMedium: TextStyle(fontFamily: 'Roboto', fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: textPrimary),
        headlineSmall: TextStyle(fontFamily: 'Roboto', fontSize: 18, fontWeight: FontWeight.w700, color: textPrimary),
        titleLarge: TextStyle(fontFamily: 'Roboto', fontSize: 16, fontWeight: FontWeight.w700, color: textPrimary),
        titleMedium: TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w600, color: textPrimary),
        bodyLarge: TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w500, color: textPrimary),
        bodyMedium: TextStyle(fontFamily: 'Roboto', fontSize: 12.5, fontWeight: FontWeight.w400, color: textSecondary),
        bodySmall: TextStyle(fontFamily: 'Roboto', fontSize: 11, fontWeight: FontWeight.w400, color: textMuted),
        labelLarge: TextStyle(fontFamily: 'Roboto', fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.2),
      ).apply(
        fontFamily: 'Roboto',
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryContainer,
          foregroundColor: Colors.white,
          minimumSize: const Size(88, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(88, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          side: const BorderSide(color: borderStrong, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(64, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: borderStrong, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: const TextStyle(color: textMuted, fontSize: 13, fontWeight: FontWeight.w400),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: borderStrong, width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: borderStrong, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: primaryContainer, width: 2.0),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: const IconThemeData(color: primary),
        titleTextStyle: const TextStyle(
          fontFamily: 'Roboto',
          color: textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
