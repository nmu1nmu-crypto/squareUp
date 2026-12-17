import 'package:material_ui/material_ui.dart';

/// Light, airy look: soft grey canvas, white rounded cards, a friendly sea
/// green for actions and "you are owed", and rose for "you owe".
class SquaredColors {
  static const green = Color(0xFF3F987C); // buttons, active tab, links
  static const greenDark = Color(0xFF2C7A61); // positive amounts on white
  static const mint = Color(0xFFDDF3EA); // "you are owed" card, pills
  static const mintStrong = Color(0xFFC6EADE);
  static const rose = Color(0xFFFCE7EC); // "you owe" card, pills
  static const roseAccent = Color(0xFFE8708E); // owe arrow
  static const owe = Color(0xFFC2416A); // negative amounts
  static const ink = Color(0xFF15171C);
  static const mutedInk = Color(0xFF6B7280);
  static const canvas = Color(0xFFF7F7FA);
  static const line = Color(0xFFECECF1);

  /// The brand icon's dark green (logo only).
  static const emeraldDeep = Color(0xFF064E3B);
}

ThemeData buildTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: SquaredColors.green,
        brightness: Brightness.light,
      ).copyWith(
        primary: SquaredColors.green,
        onPrimary: Colors.white,
        secondary: SquaredColors.greenDark,
        primaryContainer: SquaredColors.mint,
        onPrimaryContainer: SquaredColors.greenDark,
        error: SquaredColors.owe,
        surface: SquaredColors.canvas,
        surfaceContainerLowest: Colors.white,
        onSurface: SquaredColors.ink,
        onSurfaceVariant: SquaredColors.mutedInk,
        outlineVariant: SquaredColors.line,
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
      displayMedium: text.displayMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -1.5,
      ),
      displaySmall: text.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
      ),
      headlineMedium: text.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
      ),
      headlineSmall: text.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: const StadiumBorder(),
        side: const BorderSide(color: SquaredColors.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(color: Color(0xFFA0A4AE)),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: SquaredColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: SquaredColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: SquaredColors.green, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const StadiumBorder(),
      side: BorderSide.none,
    ),
    dividerTheme: const DividerThemeData(
      color: SquaredColors.line,
      thickness: 1,
      space: 1,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Soft shadow used under cards.
List<BoxShadow> softShadow(BuildContext context) => [
  BoxShadow(
    color: const Color(0xFF1B2430).withValues(alpha: 0.06),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
];

/// Colour for money you are owed.
Color owedColor(BuildContext context) => SquaredColors.greenDark;

/// Colour for money you owe.
Color oweColor(BuildContext context) => SquaredColors.owe;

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
