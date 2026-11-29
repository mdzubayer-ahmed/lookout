import 'package:flutter/material.dart';

import 'tokens.dart';

/// Gives views the colour tokens that have no Material [ColorScheme] role
/// (success, warning, info, highlight, chart colours).
///
/// Read it with `lookoutPalette(context)`.
@immutable
class LookoutColors extends ThemeExtension<LookoutColors> {
  const LookoutColors(this.palette);

  final LookoutPalette palette;

  @override
  LookoutColors copyWith({LookoutPalette? palette}) =>
      LookoutColors(palette ?? this.palette);

  @override
  LookoutColors lerp(LookoutColors? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// Material 3 themes built only from the generated design tokens.
abstract final class AppTheme {
  static ThemeData get light => _build(LookoutPalette.light, Brightness.light);
  static ThemeData get dark => _build(LookoutPalette.dark, Brightness.dark);

  static ThemeData _build(LookoutPalette p, Brightness brightness) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: p.primary,
          brightness: brightness,
        ).copyWith(
          primary: p.primary,
          onPrimary: p.onPrimary,
          surface: p.surface,
          onSurface: p.text,
          onSurfaceVariant: p.textSecondary,
          surfaceContainerHighest: p.surfaceVariant,
          outline: p.outline,
          outlineVariant: p.outlineVariant,
          error: p.error,
          onError: p.onError,
          errorContainer: p.errorContainer,
          onErrorContainer: p.onErrorContainer,
        );

    final textTheme = const TextTheme(
      displaySmall: LookoutTypography.displayPrice,
      headlineMedium: LookoutTypography.headline,
      titleLarge: LookoutTypography.title,
      titleMedium: LookoutTypography.subtitle,
      bodyLarge: LookoutTypography.body,
      bodyMedium: LookoutTypography.body,
      labelLarge: LookoutTypography.button,
      labelMedium: LookoutTypography.label,
      bodySmall: LookoutTypography.caption,
    ).apply(bodyColor: p.text, displayColor: p.text);

    const pill = StadiumBorder();
    const buttonSize = Size(
      LookoutSpacing.touchTarget,
      LookoutSpacing.touchTarget,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.surface,
      textTheme: textTheme,
      extensions: [LookoutColors(p)],
      appBarTheme: AppBarTheme(
        backgroundColor: p.surface,
        foregroundColor: p.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: LookoutElevation.card,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LookoutRadii.card),
          side: BorderSide(color: p.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.outlineVariant, thickness: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onPrimary,
          minimumSize: buttonSize,
          shape: pill,
          textStyle: LookoutTypography.button,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.primary,
          minimumSize: buttonSize,
          shape: pill,
          side: BorderSide(color: p.primary),
          textStyle: LookoutTypography.button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          minimumSize: buttonSize,
          textStyle: LookoutTypography.button,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        elevation: LookoutElevation.fab,
        shape: pill,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LookoutRadii.field),
          borderSide: BorderSide(color: p.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LookoutRadii.field),
          borderSide: BorderSide(color: p.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LookoutRadii.field),
          borderSide: BorderSide(color: p.primary, width: 2),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LookoutRadii.chip),
        ),
        labelStyle: LookoutTypography.label,
        side: BorderSide(color: p.outline),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        elevation: LookoutElevation.navBar,
        indicatorColor: p.infoContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => LookoutTypography.label.copyWith(
            color: states.contains(WidgetState.selected)
                ? p.primary
                : p.textSecondary,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? p.primary
                : p.textSecondary,
          ),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        elevation: LookoutElevation.sheet,
      ),
      dialogTheme: const DialogThemeData(elevation: LookoutElevation.dialog),
    );
  }
}

/// The token palette of the current theme. Falls back to the default light
/// or dark palette when the theme has no [LookoutColors] (bare test apps).
LookoutPalette lookoutPalette(BuildContext context) {
  final theme = Theme.of(context);
  return theme.extension<LookoutColors>()?.palette ??
      (theme.brightness == Brightness.dark
          ? LookoutPalette.dark
          : LookoutPalette.light);
}
