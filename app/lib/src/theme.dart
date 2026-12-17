import 'package:material_ui/material_ui.dart';

/// "Modern Apple" theme: lots of white space, rounded cards, soft shadows,
/// emerald and mint accents. Follows the system light/dark setting.
class SquaredColors {
  // Light mode.
  static const emerald = Color(0xFF065F46); // buttons, positive amounts, links
  static const emeraldDeep = Color(0xFF064E3B); // hero card, text on mint
  static const mint = Color(0xFFD7EFE4);
  static const owe = Color(0xFFC2410C); // "you owe" (orange, not red)
  static const ink = Color(0xFF111827);
  static const mutedInk = Color(0xFF55635D);
  static const canvas = Color(0xFFF3F6F5);

  // Dark mode.
  static const darkButton = Color(0xFF047857);
  static const darkPositive = Color(0xFF2BB383);
  static const darkMint = Color(0xFF09261D); // rgba(4,120,87,0.22) on canvas
  static const darkMintText = Color(0xFF5FD3A6);
  static const darkHero = Color(0xFF073D2E);
  static const darkOwe = Color(0xFFFDBA74);
  static const darkCanvas = Color(0xFF0A0F0D);
  static const darkCard = Color(0xFF151C19);
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: SquaredColors.emerald,
        brightness: brightness,
      ).copyWith(
        primary: dark ? SquaredColors.darkButton : SquaredColors.emerald,
        onPrimary: Colors.white,
        secondary: dark
            ? SquaredColors.darkPositive
            : SquaredColors.emeraldDeep,
        primaryContainer: dark ? SquaredColors.darkMint : SquaredColors.mint,
        onPrimaryContainer: dark
            ? SquaredColors.darkMintText
            : SquaredColors.emeraldDeep,
        error: dark ? SquaredColors.darkOwe : SquaredColors.owe,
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
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: const StadiumBorder(),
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

/// Colour for money you are owed, readable in both light and dark mode.
Color owedColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? SquaredColors.darkPositive
    : SquaredColors.emerald;

/// Colour for money you owe.
Color oweColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? SquaredColors.darkOwe
    : SquaredColors.owe;

/// The "squareUp" wordmark, with the capital U in the main green.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.style});
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = (style ?? Theme.of(context).textTheme.titleLarge)!.copyWith(
      fontWeight: FontWeight.w800,
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          const TextSpan(text: 'square'),
          TextSpan(
            text: 'U',
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
          const TextSpan(text: 'p'),
        ],
      ),
      semanticsLabel: 'squareUp',
    );
  }
}
