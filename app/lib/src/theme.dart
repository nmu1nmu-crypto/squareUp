import 'package:material_ui/material_ui.dart';

/// "Modern Apple" theme: lots of white space, rounded cards, soft shadows,
/// emerald and mint accents. Follows the system light/dark setting.
class SquaredColors {
  static const emerald = Color(0xFF10B981);
  static const emeraldDark = Color(0xFF059669);
  static const mint = Color(0xFFD1FAE5);
  static const coral = Color(0xFFF43F5E); // "you owe"
  static const ink = Color(0xFF111827);
  static const mutedInk = Color(0xFF6B7280);
  static const canvas = Color(0xFFF6F7F9);
  static const darkCanvas = Color(0xFF0D1012);
  static const darkCard = Color(0xFF171B1F);
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: SquaredColors.emerald,
        brightness: brightness,
      ).copyWith(
        primary: SquaredColors.emerald,
        onPrimary: Colors.white,
        secondary: dark ? SquaredColors.emerald : SquaredColors.emeraldDark,
        primaryContainer: dark ? const Color(0xFF064E3B) : SquaredColors.mint,
        onPrimaryContainer: dark ? SquaredColors.mint : const Color(0xFF064E3B),
        error: SquaredColors.coral,
        surface: dark ? SquaredColors.darkCanvas : SquaredColors.canvas,
        surfaceContainerLowest: dark ? SquaredColors.darkCard : Colors.white,
        onSurface: dark ? Colors.white : SquaredColors.ink,
        onSurfaceVariant: dark
            ? const Color(0xFF9CA3AF)
            : SquaredColors.mutedInk,
      );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkSparkle.splashFactory,
  );

  final text = base.textTheme.apply(
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );

  return base.copyWith(
    textTheme: text.copyWith(
      displaySmall: text.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
      ),
      headlineSmall: text.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLowest,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: SquaredColors.emerald,
      foregroundColor: Colors.white,
      shape: StadiumBorder(),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const StadiumBorder(),
      side: BorderSide.none,
    ),
    dividerTheme: DividerThemeData(
      color: scheme.onSurface.withValues(alpha: 0.06),
      thickness: 1,
      space: 1,
    ),
  );
}

/// Soft shadow used under cards in light mode.
List<BoxShadow> softShadow(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const []
    : [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.04),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ];
