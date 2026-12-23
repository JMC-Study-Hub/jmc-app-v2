// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class JmcColors {
  static const navy = Color(0xFF142D47);
  static const yellow = Color(0xFFF2D94E);
  static const paleLemon = Color(0xFFFFFDEB);
  static const white = Color(0xFFFFFFFF);
  static const charcoal = Color(0xFF292720);
  static const background = Color(0xFFF7F9FB);
  static const muted = Color(0xFF526579);
  static const divider = Color(0xFFE1E7ED);
  static const outline = Color(0xFF718397);
  static const success = Color(0xFF176C3A);
  static const successSurface = Color(0xFFE5F2E9);
}

ThemeData jmcTheme({
  required bool reduceMotion,
  Brightness brightness = Brightness.light,
}) {
  const radius = BorderRadius.all(Radius.circular(14));
  const shape = RoundedRectangleBorder(borderRadius: radius);
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xFF0D1621) : JmcColors.background;
  final seed = ColorScheme.fromSeed(
    seedColor: JmcColors.navy,
    brightness: brightness,
  );
  final scheme = dark
      ? seed.copyWith(
          primary: JmcColors.yellow,
          onPrimary: JmcColors.navy,
          primaryContainer: const Color(0xFF203247),
          onPrimaryContainer: const Color(0xFFF5F5F5),
          secondaryContainer: JmcColors.yellow,
          onSecondaryContainer: JmcColors.navy,
          surface: const Color(0xFF172638),
          surfaceContainerHighest: const Color(0xFF203247),
          onSurface: const Color(0xFFF5F5F5),
          onSurfaceVariant: const Color(0xFFA8B5C5),
          outline: const Color(0xFF8598AB),
          outlineVariant: const Color(0xFF44576C),
        )
      : seed.copyWith(
          primary: JmcColors.navy,
          onPrimary: JmcColors.white,
          primaryContainer: JmcColors.paleLemon,
          onPrimaryContainer: JmcColors.navy,
          secondaryContainer: JmcColors.yellow,
          onSecondaryContainer: JmcColors.navy,
          surface: JmcColors.white,
          onSurface: JmcColors.navy,
          onSurfaceVariant: JmcColors.muted,
          outline: JmcColors.outline,
          outlineVariant: JmcColors.divider,
        );
  final fieldBorder = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: scheme.outline),
  );
  final base = ThemeData(colorScheme: scheme);
  final text = base.textTheme;
  final headings = text.copyWith(
    headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
    headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
    titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
  );
  const buttonShape = WidgetStatePropertyAll<OutlinedBorder>(shape);
  const buttonSize = WidgetStatePropertyAll(Size(48, 48));
  const buttonPadding = WidgetStatePropertyAll(
    EdgeInsets.symmetric(horizontal: 16, vertical: 10),
  );
  const buttonStyle = ButtonStyle(
    shape: buttonShape,
    minimumSize: buttonSize,
    padding: buttonPadding,
  );
  return base.copyWith(
    textTheme: headings,
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarThemeData(
      backgroundColor: JmcColors.navy,
      foregroundColor: JmcColors.white,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: background,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      titleTextStyle: headings.titleLarge?.copyWith(color: JmcColors.white),
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: const FilledButtonThemeData(style: buttonStyle),
    elevatedButtonTheme: const ElevatedButtonThemeData(style: buttonStyle),
    outlinedButtonTheme: const OutlinedButtonThemeData(style: buttonStyle),
    textButtonTheme: const TextButtonThemeData(style: buttonStyle),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surface,
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    searchBarTheme: SearchBarThemeData(
      elevation: WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(scheme.surface),
      constraints: BoxConstraints(minHeight: 48),
      side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
      shape: buttonShape,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: scheme.surface,
      selectedColor: JmcColors.yellow,
      checkmarkColor: JmcColors.navy,
      shape: shape,
      side: BorderSide(color: scheme.outlineVariant),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.outlineVariant,
      circularTrackColor: scheme.outlineVariant,
      borderRadius: BorderRadius.all(Radius.circular(4)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: JmcColors.yellow,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      indicatorShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? JmcColors.navy
              : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelSmall?.copyWith(
          fontSize: 11,
          letterSpacing: 0,
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    pageTransitionsTheme: reduceMotion
        ? PageTransitionsTheme(
            builders: {
              for (final platform in TargetPlatform.values)
                platform: const _ReducedMotionTransitions(),
            },
          )
        : null,
  );
}

class _ReducedMotionTransitions extends PageTransitionsBuilder {
  const _ReducedMotionTransitions();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
