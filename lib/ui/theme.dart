import 'package:flutter/material.dart';

/// Colours that are the same in both themes.
abstract final class AppColors {
  static const brandBlue = Color(0xFF2163F7);
  static const brandNavy = Color(0xFF00041F);
  static const scrim = Color(0xBF000000);

  /// Fallback cover colours, picked per show from its title. Dark in both
  /// themes so the white title on them stays readable.
  static const covers = [
    Color(0xFF1F4E5F),
    Color(0xFF4A3A6B),
    Color(0xFF6B3F2A),
    Color(0xFF2F5541),
    Color(0xFF5C2E45),
    Color(0xFF29456E),
  ];
}

/// Colours that change between the light and dark theme.
/// Read with `context.c.text`, `context.c.surface` and so on.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.background,
    required this.surface,
    required this.raised,
    required this.text,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.track,
    required this.outline,
    required this.logoSquare,
  });

  final Color background, surface, raised, text, muted;

  /// Button fill and its label.
  final Color accent, onAccent;

  /// Blue for text, icons, active tabs and progress: readable on [background].
  final Color accentText;
  final Color track, outline;

  /// The square in the logo: white on dark, navy on light.
  final Color logoSquare;

  static const dark = Palette(
    background: Color(0xFF00041F),
    surface: Color(0xFF0B1033),
    raised: Color(0xFF161C45),
    text: Color(0xFFF2F4FA),
    muted: Color(0xFFA3AACB),
    accent: AppColors.brandBlue,
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFF7FA6FF),
    track: Color(0xFF2A3160),
    outline: Color(0xFF4A5290),
    logoSquare: Color(0xFFFFFFFF),
  );

  static const light = Palette(
    background: Color(0xFFF6F7FB),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFE8EBF5),
    text: AppColors.brandNavy,
    muted: Color(0xFF4B5275),
    accent: AppColors.brandBlue,
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFF1A4FD0),
    track: Color(0xFFD3D8EA),
    outline: Color(0xFF8A91B4),
    logoSquare: AppColors.brandNavy,
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) => t < 0.5 || other == null ? this : other;
}

extension PaletteOf on BuildContext {
  Palette get c => Theme.of(this).extension<Palette>()!;
}

abstract final class Space {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0, xxl = 32.0;
}

abstract final class Radii {
  static const card = 6.0, panel = 12.0, pill = 999.0;
}

const headingFont = 'Quicksand';
const subheadingFont = 'Lora';

/// Lora italic, for subheadings: "Season 2 · Episode 3", taglines.
TextStyle subheading(BuildContext context, {double size = 14}) => TextStyle(
  fontFamily: subheadingFont,
  fontStyle: FontStyle.italic,
  fontWeight: FontWeight.w500,
  fontSize: size,
  height: 1.35,
  color: context.c.muted,
);

ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final scheme = ColorScheme(
    brightness: brightness,
    surface: p.background,
    surfaceContainerLowest: p.background,
    surfaceContainerLow: p.surface,
    surfaceContainer: p.surface,
    surfaceContainerHigh: p.raised,
    surfaceContainerHighest: p.raised,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    primary: p.accent,
    onPrimary: p.onAccent,
    secondary: p.accentText,
    onSecondary: p.onAccent,
    secondaryContainer: p.raised,
    onSecondaryContainer: p.text,
    error: const Color(0xFFE5484D),
    onError: Colors.white,
    outline: p.outline,
    outlineVariant: p.track,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: headingFont, extensions: [p]);
  final text = base.textTheme.apply(bodyColor: p.text, displayColor: p.text);
  TextStyle heading(TextStyle? s, double size) =>
      (s ?? const TextStyle()).copyWith(fontWeight: FontWeight.w700, fontSize: size, height: 1.15);
  TextStyle body(TextStyle? s, double size, [FontWeight w = FontWeight.w500]) =>
      (s ?? const TextStyle()).copyWith(fontSize: size, fontWeight: w);
  return base.copyWith(
    scaffoldBackgroundColor: p.background,
    iconTheme: IconThemeData(color: p.text),
    textTheme: text.copyWith(
      headlineMedium: heading(text.headlineMedium, 28),
      headlineSmall: heading(text.headlineSmall, 24),
      titleLarge: heading(text.titleLarge, 20),
      titleMedium: heading(text.titleMedium, 17),
      bodyLarge: body(text.bodyLarge, 16),
      bodyMedium: body(text.bodyMedium, 14),
      bodySmall: body(text.bodySmall, 12).copyWith(color: p.muted),
      labelLarge: body(text.labelLarge, 15, FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        textStyle: const TextStyle(fontFamily: headingFont, fontSize: 15, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accentText,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontFamily: headingFont, fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.background,
      indicatorColor: Colors.transparent,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      height: 60,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: s.contains(WidgetState.selected) ? p.text : p.muted,
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accentText,
      inactiveTrackColor: p.track,
      thumbColor: p.accentText,
      trackHeight: 4,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accentText),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onAccent : p.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.raised),
    ),
    dividerTheme: DividerThemeData(color: p.raised),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.surface),
    dialogTheme: DialogThemeData(backgroundColor: p.surface),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.raised,
      contentTextStyle: TextStyle(fontFamily: headingFont, color: p.text, fontWeight: FontWeight.w500),
      actionTextColor: p.accentText,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}
