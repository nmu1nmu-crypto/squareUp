import 'package:material_ui/material_ui.dart';

/// The app's colours for one brightness. Screens read them with
/// `context.sq`, so every screen follows the light/dark choice.
@immutable
class SquaredPalette extends ThemeExtension<SquaredPalette> {
  const SquaredPalette({
    required this.green,
    required this.greenDark,
    required this.mint,
    required this.mintStrong,
    required this.rose,
    required this.roseAccent,
    required this.owe,
    required this.ink,
    required this.mutedInk,
    required this.canvas,
    required this.card,
    required this.line,
    required this.settledCard,
    required this.tabInactive,
    required this.isDark,
  });

  final Color green; // buttons, active tab, links
  final Color greenDark; // positive amounts
  final Color mint; // "you are owed" card, pills
  final Color mintStrong;
  final Color rose; // "you owe" card, pills
  final Color roseAccent; // owe arrow
  final Color owe; // negative amounts
  final Color ink; // main text
  final Color mutedInk; // secondary text
  final Color canvas; // page background
  final Color card; // cards, sheets, inputs
  final Color line; // dividers and outlines
  final Color settledCard; // a fully settled group's row
  final Color tabInactive;
  final bool isDark;

  /// Light, airy look: soft grey canvas, white rounded cards, a friendly sea
  /// green for actions and "you are owed", and rose for "you owe".
  static const light = SquaredPalette(
    green: Color(0xFF3F987C),
    greenDark: Color(0xFF2C7A61),
    mint: Color(0xFFDDF3EA),
    mintStrong: Color(0xFFC6EADE),
    rose: Color(0xFFFCE7EC),
    roseAccent: Color(0xFFE8708E),
    owe: Color(0xFFC2416A),
    ink: Color(0xFF15171C),
    mutedInk: Color(0xFF6B7280),
    canvas: Color(0xFFF7F7FA),
    card: Colors.white,
    line: Color(0xFFECECF1),
    settledCard: Color(0xFFE4E6EB),
    tabInactive: Color(0xFF8A8F9C),
    isDark: false,
  );

  /// Near-black canvas with slightly lifted cards, brighter greens and pinks
  /// so amounts stay readable.
  static const dark = SquaredPalette(
    green: Color(0xFF3F987C),
    greenDark: Color(0xFF5FD3A6),
    mint: Color(0xFF173A2F),
    mintStrong: Color(0xFF1F4A3C),
    rose: Color(0xFF3D1E29),
    roseAccent: Color(0xFFF08AA4),
    owe: Color(0xFFF58FA8),
    ink: Color(0xFFECEFF2),
    mutedInk: Color(0xFF9CA3AF),
    canvas: Color(0xFF0D1012),
    card: Color(0xFF1A1E22),
    line: Color(0xFF2A3037),
    settledCard: Color(0xFF131619),
    tabInactive: Color(0xFF7D838F),
    isDark: true,
  );

  @override
  SquaredPalette copyWith() => this;

  @override
  SquaredPalette lerp(SquaredPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return SquaredPalette(
      green: l(green, other.green),
      greenDark: l(greenDark, other.greenDark),
      mint: l(mint, other.mint),
      mintStrong: l(mintStrong, other.mintStrong),
      rose: l(rose, other.rose),
      roseAccent: l(roseAccent, other.roseAccent),
      owe: l(owe, other.owe),
      ink: l(ink, other.ink),
      mutedInk: l(mutedInk, other.mutedInk),
      canvas: l(canvas, other.canvas),
      card: l(card, other.card),
      line: l(line, other.line),
      settledCard: l(settledCard, other.settledCard),
      tabInactive: l(tabInactive, other.tabInactive),
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

/// Fixed brand colours that do not change with the theme.
class SquaredColors {
  /// The brand icon's dark green (logo only).
  static const emeraldDeep = Color(0xFF064E3B);
}

extension SquaredPaletteContext on BuildContext {
  /// Colours for the current light/dark theme.
  SquaredPalette get sq =>
      Theme.of(this).extension<SquaredPalette>() ?? SquaredPalette.light;
}

ThemeData buildTheme([Brightness brightness = Brightness.light]) {
  final c = brightness == Brightness.dark
      ? SquaredPalette.dark
      : SquaredPalette.light;
  final scheme =
      ColorScheme.fromSeed(seedColor: c.green, brightness: brightness).copyWith(
        primary: c.green,
        onPrimary: Colors.white,
        secondary: c.greenDark,
        primaryContainer: c.mint,
        onPrimaryContainer: c.greenDark,
        error: c.owe,
        surface: c.canvas,
        surfaceContainerLowest: c.card,
        surfaceContainerLow: c.card,
        surfaceContainer: c.card,
        surfaceContainerHigh: c.card,
        surfaceContainerHighest: c.line,
        onSurface: c.ink,
        onSurfaceVariant: c.mutedInk,
        outlineVariant: c.line,
      );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkSparkle.splashFactory,
    extensions: [c],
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
      // The text theme has no sizes yet at this point (they're merged in
      // later), so without one every sub-page title fell back to 14pt.
      // 22pt matches Material's titleLarge; tabs use headlineMedium.
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 22,
        height: 1.27,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: const StadiumBorder(),
        // Same typeface as the rest of the app (the platform default).
        textStyle: TextStyle(
          fontFamily: text.labelLarge?.fontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 17,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: const StadiumBorder(),
        side: BorderSide(color: c.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      hintStyle: TextStyle(
        color: c.isDark ? const Color(0xFF6B717C) : const Color(0xFFA0A4AE),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.green, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const StadiumBorder(),
      side: BorderSide.none,
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dialogTheme: DialogThemeData(backgroundColor: c.card),
    popupMenuTheme: PopupMenuThemeData(color: c.card),
  );
}

/// Soft shadow used under cards.
List<BoxShadow> softShadow(BuildContext context) => [
  BoxShadow(
    color: context.sq.isDark
        ? Colors.black.withValues(alpha: 0.35)
        : const Color(0xFF1B2430).withValues(alpha: 0.06),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
];

/// Colour for money you are owed.
Color owedColor(BuildContext context) => context.sq.greenDark;

/// Colour for money you owe.
Color oweColor(BuildContext context) => context.sq.owe;

/// The "squareUp365" wordmark: the capital U in the main green, 365 lighter.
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
          TextSpan(
            text: '365',
            style: TextStyle(
              fontWeight: FontWeight.w500,
              color: (base.color ?? Theme.of(context).colorScheme.onSurface)
                  .withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
      semanticsLabel: 'squareUp365',
    );
  }
}

/// Red used to outline a required field that is still empty.
Color requiredColor(BuildContext context) =>
    context.sq.isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);

/// [decoration] with a red outline while a required field is [missing].
///
/// Once the person types something the field goes back to its usual outline,
/// so only the fields still needed to save stand out.
InputDecoration requiredDecoration(
  BuildContext context,
  InputDecoration decoration, {
  required bool missing,
}) {
  if (!missing) return decoration;
  final red = requiredColor(context);
  OutlineInputBorder outline(double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: red, width: width),
  );
  return decoration.copyWith(
    enabledBorder: outline(1.2),
    focusedBorder: outline(1.8),
    border: outline(1.2),
  );
}

/// Rebuilds [builder] whenever [controller]'s text changes, with whether it is
/// still empty, so a required field can drop its red outline as soon as it's
/// filled in.
class RequiredListener extends StatelessWidget {
  const RequiredListener({
    super.key,
    required this.controller,
    required this.builder,
  });

  final TextEditingController controller;
  final Widget Function(BuildContext context, bool missing) builder;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) =>
            builder(context, value.text.trim().isEmpty),
      );
}
