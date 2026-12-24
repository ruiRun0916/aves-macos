import 'dart:io';

import 'package:aves/theme/styles.dart';
import 'package:aves/widgets/aves_app.dart';
import 'package:aves/widgets/settings/language/locales.dart';
import 'package:aves_utils/aves_utils.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class Themes {
  static String asButtonLabel(String s) => s.toUpperCase();

  static TextStyle searchFieldStyle(BuildContext context) => Theme.of(context).textTheme.bodyLarge!;

  static Color overlayBackgroundColor({
    required Brightness brightness,
    required bool blurred,
  }) {
    switch (brightness) {
      case .dark:
        return blurred ? Colors.black26 : Colors.black45;
      case .light:
        return blurred ? Colors.white54 : const Color(0xCCFFFFFF);
    }
  }

  static bool _isDarkTheme(ColorScheme colors) => colors.brightness == Brightness.dark && colors.surface != Colors.black;

  static Color firstLayerColor(BuildContext context) => _schemeFirstLayer(Theme.of(context).colorScheme);

  static Color _schemeFirstLayer(ColorScheme colors) => _isDarkTheme(colors) ? colors.surfaceContainer : colors.surface;

  static Color _schemeCardLayer(ColorScheme colors) => _isDarkTheme(colors) ? _schemeSecondLayer(colors) : colors.surfaceContainerLow;

  static Color secondLayerColor(BuildContext context) => _schemeSecondLayer(Theme.of(context).colorScheme);

  static Color _schemeSecondLayer(ColorScheme colors) => _isDarkTheme(colors) ? colors.surfaceContainerHigh : colors.surfaceContainer;

  static Color thirdLayerColor(BuildContext context) => _schemeThirdLayer(Theme.of(context).colorScheme);

  static Color _schemeThirdLayer(ColorScheme colors) => _isDarkTheme(colors) ? colors.surfaceContainerHighest : colors.surfaceContainerHigh;

  static Color _unselectedWidgetColor(ColorScheme colors) => colors.onSurface.withValues(alpha: .6);

  static Color backgroundTextColor(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Color.alphaBlend(colors.surfaceTint, colors.onSurface).withValues(alpha: .5);
  }

  static final _typography = Typography.material2021(platform: TargetPlatform.android);
  static final _macosTypography = Typography.material2021(platform: TargetPlatform.macOS);

  static ThemeData _baseTheme(ColorScheme colors, bool deviceInitialized) {
    final isMac = Platform.isMacOS;
    final isDark = colors.brightness == Brightness.dark;
    return ThemeData(
      // COLOR
      brightness: colors.brightness,
      canvasColor: _schemeSecondLayer(colors),
      cardColor: _schemeCardLayer(colors),
      colorScheme: colors,
      dividerColor: colors.outlineVariant,
      scaffoldBackgroundColor: _schemeFirstLayer(colors),
      splashFactory: isMac ? NoSplash.splashFactory : null,
      hoverColor: isMac ? (isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.045)) : null,
      highlightColor: isMac ? (isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08)) : null,
      // TYPOGRAPHY & ICONOGRAPHY
      iconTheme: _iconTheme(colors),
      typography: isMac ? _macosTypography : _typography,
      // COMPONENT THEMES
      dividerTheme: isMac ? DividerThemeData(color: colors.outlineVariant, thickness: 1, space: 1) : null,
      filledButtonTheme: isMac
          ? FilledButtonThemeData(
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                minimumSize: const Size(0, 30),
              ),
            )
          : null,
      outlinedButtonTheme: isMac
          ? OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                minimumSize: const Size(0, 30),
              ),
            )
          : null,
      bottomNavigationBarTheme: _bottomNavigationBarTheme(colors),
      checkboxTheme: _checkboxTheme(colors),
      drawerTheme: _drawerTheme(colors),
      floatingActionButtonTheme: _floatingActionButtonTheme(colors),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: _schemeFirstLayer(colors),
        selectedIconTheme: IconThemeData(color: colors.primary, fill: 1),
        unselectedIconTheme: IconThemeData(color: _unselectedWidgetColor(colors)),
        selectedLabelTextStyle: TextStyle(color: colors.primary),
        unselectedLabelTextStyle: TextStyle(color: _unselectedWidgetColor(colors)),
      ),
      radioTheme: _radioTheme(colors),
      sliderTheme: _sliderTheme(colors),
      tabBarTheme: TabBarThemeData(indicatorColor: colors.primary),
      tooltipTheme: _tooltipTheme,
    );
  }

  static BottomNavigationBarThemeData _bottomNavigationBarTheme(ColorScheme colors) {
    final iconTheme = _iconTheme(colors);
    return BottomNavigationBarThemeData(
      elevation: 0,
      selectedIconTheme: iconTheme.copyWith(color: colors.primary, fill: 1),
      unselectedIconTheme: iconTheme.copyWith(color: _unselectedWidgetColor(colors)),
    );
  }

  static CheckboxThemeData _checkboxTheme(ColorScheme colors) => CheckboxThemeData(
    side: BorderSide(width: 2.0, color: _unselectedWidgetColor(colors)),
  );

  static DrawerThemeData _drawerTheme(ColorScheme colors) => DrawerThemeData(
    backgroundColor: _schemeSecondLayer(colors),
  );

  static IconThemeData _iconTheme(ColorScheme colors) => IconThemeData(
    // increased weight (from default 400 to 600)
    // applied to variable fonts from `material_symbols_icons`,
    // to match the fixed-weight icons from `flutter_material_design_icons`
    weight: 600,
    grade: 0,
    opticalSize: 48,
    color: colors.onSurface,
  );

  static const _listTileTheme = ListTileThemeData(
    contentPadding: EdgeInsets.symmetric(horizontal: 16),
  );

  static PopupMenuThemeData _popupMenuTheme(ColorScheme colors, TextTheme textTheme) {
    return PopupMenuThemeData(
      color: _schemeSecondLayer(colors),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        // adapted from M3 defaults
        final TextStyle style = textTheme.labelLarge!;
        if (states.contains(WidgetState.disabled)) {
          return style.apply(color: colors.onSurface.withValues(alpha: .38));
        }
        return style.apply(color: colors.onSurface);
      }),
      iconColor: colors.onSurface,
    );
  }

  static FloatingActionButtonThemeData _floatingActionButtonTheme(ColorScheme colors) {
    return FloatingActionButtonThemeData(
      foregroundColor: colors.onPrimary,
      backgroundColor: colors.primary,
    );
  }

  // adapted from M3 defaults
  static RadioThemeData _radioTheme(ColorScheme colors) => RadioThemeData(
    fillColor: WidgetStateProperty.resolveWith<Color>((states) {
      if (states.contains(WidgetState.selected)) {
        if (states.contains(WidgetState.disabled)) {
          return colors.onSurface.withValues(alpha: .38);
        }
        return colors.primary;
      }
      if (states.contains(WidgetState.disabled)) {
        return colors.onSurface.withValues(alpha: .38);
      }
      if (states.contains(WidgetState.pressed)) {
        return colors.onSurface;
      }
      if (states.contains(WidgetState.hovered)) {
        return colors.onSurface;
      }
      if (states.contains(WidgetState.focused)) {
        return colors.onSurface;
      }
      return _unselectedWidgetColor(colors);
    }),
  );

  static SliderThemeData _sliderTheme(ColorScheme colors) {
    if (Platform.isMacOS) {
      return SliderThemeData(
        trackHeight: 3,
        activeTrackColor: colors.primary,
        inactiveTrackColor: colors.onSurface.withValues(alpha: 0.14),
        thumbColor: Colors.white,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5, elevation: 2),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        overlayColor: colors.primary.withValues(alpha: 0.12),
      );
    }
    return SliderThemeData(
      inactiveTrackColor: colors.primary.withValues(alpha: .24),
    );
  }

  static SnackBarThemeData _snackBarTheme(ColorScheme colors) => SnackBarThemeData(
    actionTextColor: colors.primary,
    behavior: SnackBarBehavior.floating,
  );

  static const _tooltipTheme = TooltipThemeData(
    verticalOffset: 32,
  );

  // light

  static final _lightThemeTypo = _typography.black;
  static final _lightTitleColor = _lightThemeTypo.titleMedium!.color!;
  static final _lightLabelColor = _lightThemeTypo.labelMedium!.color!;
  static const _lightActionIconColor = Color(0xAA000000);
  static const _lightOnSurface = Colors.black;

  static ColorScheme _macosLightColorScheme() => const ColorScheme(
        brightness: Brightness.light,
        primary: Color(0xFF007AFF),
        onPrimary: Colors.white,
        primaryContainer: Color(0x21007AFF),
        onPrimaryContainer: Color(0xFF0066D6),
        secondary: Color(0xFF007AFF),
        onSecondary: Colors.white,
        secondaryContainer: Color(0xFFE8E8ED),
        onSecondaryContainer: Color(0xFF1D1D1F),
        error: Color(0xFFFF3B30),
        onError: Colors.white,
        surface: Color(0xFFFFFFFF),
        onSurface: Color(0xFF1D1D1F),
        onSurfaceVariant: Color(0xFF6E6E73),
        surfaceContainerLowest: Color(0xFFFFFFFF),
        surfaceContainerLow: Color(0xFFF2F2F5),
        surfaceContainer: Color(0xFFF6F6F8),
        surfaceContainerHigh: Color(0xFFECECF0),
        surfaceContainerHighest: Color(0xFFE5E5EA),
        outline: Color(0x33000000),
        outlineVariant: Color(0x1A000000),
        surfaceTint: Colors.transparent,
      );

  static ColorScheme _macosDarkColorScheme({bool pureBlack = false}) => ColorScheme(
        brightness: Brightness.dark,
        primary: const Color(0xFF0A84FF),
        onPrimary: Colors.white,
        primaryContainer: const Color(0x330A84FF),
        onPrimaryContainer: const Color(0xFF409CFF),
        secondary: const Color(0xFF0A84FF),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFF2C2C30),
        onSecondaryContainer: const Color(0xFFF5F5F7),
        error: const Color(0xFFFF453A),
        onError: Colors.white,
        surface: pureBlack ? Colors.black : const Color(0xFF141416),
        onSurface: const Color(0xFFF5F5F7),
        onSurfaceVariant: const Color(0xFF98989D),
        surfaceContainerLowest: pureBlack ? Colors.black : const Color(0xFF101012),
        surfaceContainerLow: const Color(0xFF1E1E21),
        surfaceContainer: const Color(0xFF1C1C1F),
        surfaceContainerHigh: const Color(0xFF242428),
        surfaceContainerHighest: const Color(0xFF2C2C30),
        outline: const Color(0x33FFFFFF),
        outlineVariant: const Color(0x1FFFFFFF),
        surfaceTint: Colors.transparent,
      );

  static ThemeData lightTheme(Color accentColor, bool deviceInitialized, KnownLocale locale) {
    final isMac = Platform.isMacOS;
    final onAccent = ColorUtils.textColorOn(accentColor);
    final colors = isMac
        ? _macosLightColorScheme()
        : ColorScheme.fromSeed(
            seedColor: accentColor,
            brightness: Brightness.light,
            primary: accentColor,
            onPrimary: onAccent,
            secondary: accentColor,
            onSecondary: onAccent,
            onSurface: _lightOnSurface,
          );
    final textTheme = isMac
        ? _macosTypography.black.apply(fontFamilyFallback: const ['.SF NS Text', 'PingFang SC', 'Hiragino Sans GB'])
        : _lightThemeTypo;
    return _baseTheme(colors, deviceInitialized).copyWith(
      // TYPOGRAPHY & ICONOGRAPHY
      textTheme: textTheme,
      // COMPONENT THEMES
      appBarTheme: AppBarTheme(
        backgroundColor: _schemeFirstLayer(colors),
        // `foregroundColor` is used by icons
        foregroundColor: _lightActionIconColor,
        // `titleTextStyle.color` is used by text
        titleTextStyle: AStyles.pageTitleTextStyle(locale).copyWith(color: _lightTitleColor),
        // `systemOverlayStyle` is assumed by the app to never be null
        systemOverlayStyle: deviceInitialized ? AvesApp.systemUIStyleForBrightness(colors.brightness, _schemeFirstLayer(colors)) : const SystemUiOverlayStyle(),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isMac ? const Color(0xFFF6F6F8) : _schemeSecondLayer(colors),
        shape: isMac
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: colors.outlineVariant),
              )
            : null,
        titleTextStyle: AStyles.pageTitleTextStyle(locale).copyWith(color: _lightTitleColor),
      ),
      listTileTheme: _listTileTheme.copyWith(
        iconColor: _lightActionIconColor,
      ),
      popupMenuTheme: _popupMenuTheme(colors, textTheme),
      snackBarTheme: _snackBarTheme(colors),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isMac ? colors.primary : _lightLabelColor,
          shape: isMac ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)) : null,
        ),
      ),
    );
  }

  // dark

  static final _darkThemeTypo = _typography.white;
  static final _darkTitleColor = _darkThemeTypo.titleMedium!.color!;
  static final _darkBodyColor = _darkThemeTypo.bodyMedium!.color!;
  static final _darkLabelColor = _darkThemeTypo.labelMedium!.color!;
  static const _darkOnSurface = Colors.white;

  static ColorScheme _darkColorScheme(Color accentColor, {bool pureBlack = false}) {
    if (Platform.isMacOS) {
      return _macosDarkColorScheme(pureBlack: pureBlack);
    }
    final onAccent = ColorUtils.textColorOn(accentColor);
    final colors = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: Brightness.dark,
      primary: accentColor,
      onPrimary: onAccent,
      secondary: accentColor,
      onSecondary: onAccent,
      onSurface: _darkOnSurface,
    );
    return colors;
  }

  static ThemeData _baseDarkTheme(ColorScheme colors, bool deviceInitialized, KnownLocale locale) {
    final isMac = Platform.isMacOS;
    final textTheme = isMac
        ? _macosTypography.white.apply(fontFamilyFallback: const ['.SF NS Text', 'PingFang SC', 'Hiragino Sans GB'])
        : _darkThemeTypo;
    return _baseTheme(colors, deviceInitialized).copyWith(
      // TYPOGRAPHY & ICONOGRAPHY
      textTheme: textTheme,
      // COMPONENT THEMES
      appBarTheme: AppBarTheme(
        backgroundColor: _schemeFirstLayer(colors),
        // `foregroundColor` is used by icons
        foregroundColor: _darkTitleColor,
        // `titleTextStyle.color` is used by text
        titleTextStyle: AStyles.pageTitleTextStyle(locale).copyWith(color: _darkTitleColor),
        // `systemOverlayStyle` is assumed by the app to never be null
        systemOverlayStyle: deviceInitialized ? AvesApp.systemUIStyleForBrightness(colors.brightness, _schemeFirstLayer(colors)) : const SystemUiOverlayStyle(),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isMac ? const Color(0xFF242428) : _schemeSecondLayer(colors),
        shape: isMac
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: colors.outlineVariant),
              )
            : null,
        titleTextStyle: AStyles.pageTitleTextStyle(locale).copyWith(color: _darkTitleColor),
      ),
      listTileTheme: _listTileTheme,
      popupMenuTheme: _popupMenuTheme(colors, textTheme),
      snackBarTheme: _snackBarTheme(colors).copyWith(
        backgroundColor: _schemeSecondLayer(colors),
        contentTextStyle: TextStyle(
          color: _darkBodyColor,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isMac ? colors.primary : _darkLabelColor,
          shape: isMac ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)) : null,
        ),
      ),
    );
  }

  static ThemeData darkTheme(Color accentColor, bool deviceInitialized, KnownLocale locale) {
    final colors = _darkColorScheme(accentColor);
    return _baseDarkTheme(colors, deviceInitialized, locale);
  }

  // black

  static ThemeData blackTheme(Color accentColor, bool deviceInitialized, KnownLocale locale) {
    final colors = Platform.isMacOS
        ? _darkColorScheme(accentColor, pureBlack: true)
        : _darkColorScheme(accentColor).copyWith(
            surface: Colors.black,
          );
    return _baseDarkTheme(colors, deviceInitialized, locale);
  }
}
