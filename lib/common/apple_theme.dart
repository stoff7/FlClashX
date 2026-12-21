import 'package:flutter/material.dart';

class AppDesignTokens {
  const AppDesignTokens._();

  // Light palette (TG / Apple Native)
  static const lightCanvas = Color(0xFFF2F2F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceSubtle = Color(0xFFF7F7FA);
  static const lightBorder = Color(0xFFD1D1D6);
  static const lightGreen = Color(0xFF34C759);
  static const lightAmber = Color(0xFFFF9500);
  static const lightRed = Color(0xFFFF3B30);

  // Dark palette (TG / Apple Native)
  static const darkCanvas = Color(0xFF0E0F12);
  static const darkSurface = Color(0xFF17191E);
  static const darkSurfaceSubtle = Color(0xFF1E2128);
  static const darkBorder = Color(0xFF2C303A);
  static const darkGreen = Color(0xFF30D158);
  static const darkAmber = Color(0xFFFF9F0A);
  static const darkRed = Color(0xFFFF453A);

  static const double cardRadius = 16;
  static const double controlRadius = 12;
  static const double buttonRadius = 14;
  static const double sheetRadius = 20;

  static const Duration fastMotion = Duration(milliseconds: 150);
  static const Duration standardMotion = Duration(milliseconds: 180);

  static Color green(Brightness b) =>
      b == Brightness.dark ? darkGreen : lightGreen;

  static Color amber(Brightness b) =>
      b == Brightness.dark ? darkAmber : lightAmber;

  static Color red(Brightness b) => b == Brightness.dark ? darkRed : lightRed;

  static Color delayColor(int delay, Brightness b) {
    if (delay < 0) return red(b);
    if (delay < 120) return green(b);
    if (delay <= 250) return amber(b);
    return red(b);
  }
}

ThemeData buildAppTheme({
  required ColorScheme colorScheme,
  required Brightness brightness,
  required PageTransitionsTheme pageTransitionsTheme,
  bool pureBlack = false,
}) {
  final isDark = brightness == Brightness.dark;
  final canvasColor = isDark
      ? (pureBlack ? Colors.black : AppDesignTokens.darkCanvas)
      : AppDesignTokens.lightCanvas;
  final surfaceColor = isDark
      ? (pureBlack ? const Color(0xFF0D0D10) : AppDesignTokens.darkSurface)
      : AppDesignTokens.lightSurface;
  final subtleSurface = isDark
      ? (pureBlack ? const Color(0xFF141418) : AppDesignTokens.darkSurfaceSubtle)
      : AppDesignTokens.lightSurfaceSubtle;
  final borderColor = (isDark
          ? AppDesignTokens.darkBorder
          : AppDesignTokens.lightBorder)
      .withValues(alpha: isDark ? 0.75 : 0.65);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme.copyWith(
      surface: surfaceColor,
      surfaceContainerLowest: canvasColor,
      surfaceContainerLow: surfaceColor,
      surfaceContainer: subtleSurface,
      outlineVariant: borderColor,
    ),
    scaffoldBackgroundColor: canvasColor,
    pageTransitionsTheme: pageTransitionsTheme,
    visualDensity: VisualDensity.adaptivePlatformDensity,
    appBarTheme: AppBarTheme(
      backgroundColor: canvasColor,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: colorScheme.onSurface,
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
    ),
    cardTheme: CardThemeData(
      color: surfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.cardRadius),
        side: BorderSide(color: borderColor, width: 1),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: borderColor,
      thickness: 0.75,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: subtleSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.controlRadius),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.controlRadius),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.controlRadius),
        borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDesignTokens.buttonRadius),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: subtleSurface,
      selectedColor: colorScheme.primary.withValues(alpha: isDark ? 0.22 : 0.14),
      side: BorderSide(color: borderColor),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.controlRadius),
      ),
      labelStyle: TextStyle(
        color: colorScheme.onSurface,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDesignTokens.sheetRadius),
        side: BorderSide(color: borderColor),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppDesignTokens.sheetRadius),
        ),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: borderColor,
      indicatorSize: TabBarIndicatorSize.tab,
      labelColor: colorScheme.primary,
      unselectedLabelColor: colorScheme.onSurfaceVariant,
      labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: colorScheme.primary.withValues(alpha: isDark ? 0.2 : 0.12),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: canvasColor,
      indicatorColor: colorScheme.primary.withValues(alpha: isDark ? 0.2 : 0.12),
    ),
  );
}
