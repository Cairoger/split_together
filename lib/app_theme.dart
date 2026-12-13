import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'warm_ui.dart';

Widget _press(BuildContext context, Set<WidgetState> states, Widget? child) {
  final down = states.contains(WidgetState.pressed);
  return AnimatedScale(
    scale: down && !WarmMotion.reduced(context) ? .96 : 1,
    duration: WarmMotion.reduced(context)
        ? Duration.zero
        : Duration(milliseconds: down ? 85 : 140),
    curve: down ? Curves.easeOut : Curves.easeOutBack,
    child: child,
  );
}

abstract final class LedgerStyle {
  static const brand = Color(0xFF145A42);
  static const radius = BorderRadius.all(Radius.circular(20));
  static const fieldRadius = BorderRadius.all(Radius.circular(14));
  static const pagePadding = EdgeInsets.fromLTRB(16, 8, 16, 28);
  static const inset = EdgeInsets.all(16);
  static const touchTarget = Size(48, 48);
}

final lightTheme = _buildTheme(Brightness.light);
final darkTheme = _buildTheme(Brightness.dark);

ThemeData _buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xFF101A17) : const Color(0xFFFAF9F3);
  final primary = dark ? const Color(0xFF71DFB9) : LedgerStyle.brand;
  final colors = ColorScheme.fromSeed(
    seedColor: LedgerStyle.brand,
    brightness: brightness,
    primary: primary,
    onPrimary: dark ? const Color(0xFF10392C) : Colors.white,
    surface: dark ? const Color(0xFF192823) : Colors.white,
    onSurface: dark ? const Color(0xFFE6F2EC) : const Color(0xFF113D31),
    onSurfaceVariant: dark ? const Color(0xFFB4C9BE) : const Color(0xFF49645A),
    tertiaryContainer: dark ? const Color(0xFF5B3F1D) : const Color(0xFFFFE3BB),
    onTertiaryContainer: dark
        ? const Color(0xFFFFE6C5)
        : const Color(0xFF673C0B),
    error: dark ? const Color(0xFFFFAAA2) : const Color(0xFFA13632),
    onError: dark ? const Color(0xFF5A1917) : Colors.white,
    outlineVariant: dark ? const Color(0xFF364A41) : const Color(0xFFD6E4DA),
    primaryContainer: dark ? const Color(0xFF244B3D) : const Color(0xFFDFF4E9),
    onPrimaryContainer: dark ? const Color(0xFFABEFD1) : LedgerStyle.brand,
  );
  final componentShape = RoundedRectangleBorder(
    borderRadius: LedgerStyle.fieldRadius,
  );
  final panelShape = RoundedRectangleBorder(
    borderRadius: LedgerStyle.radius,
    side: BorderSide(color: colors.outlineVariant),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: LedgerStyle.fieldRadius,
    borderSide: BorderSide(color: colors.outline),
  );
  final focusSide = WidgetStateProperty.resolveWith<BorderSide?>(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: colors.onSurface, width: 2)
        : null,
  );
  return ThemeData(
    useMaterial3: true,
    textTheme: const TextTheme(
      titleLarge: TextStyle(fontWeight: FontWeight.w700),
      titleMedium: TextStyle(fontWeight: FontWeight.w600),
      titleSmall: TextStyle(fontWeight: FontWeight.w600),
      labelLarge: TextStyle(fontWeight: FontWeight.w600),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: componentShape,
      backgroundColor: colors.inverseSurface,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      collapsedIconColor: colors.onSurfaceVariant,
      iconColor: colors.primary,
      shape: const RoundedRectangleBorder(borderRadius: LedgerStyle.radius),
      collapsedShape: const RoundedRectangleBorder(
        borderRadius: LedgerStyle.radius,
      ),
    ),
    colorScheme: colors,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: LedgerStyle.touchTarget,
        shape: componentShape,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ).copyWith(side: focusSide, foregroundBuilder: _press),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: LedgerStyle.touchTarget,
        shape: componentShape,
      ).copyWith(side: focusSide, foregroundBuilder: _press),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: LedgerStyle.touchTarget,
        shape: componentShape,
      ).copyWith(side: focusSide, foregroundBuilder: _press),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: LedgerStyle.touchTarget)
          .copyWith(foregroundBuilder: _press),
    ),
    listTileTheme: ListTileThemeData(
      minTileHeight: 52,
      minVerticalPadding: 8,
      horizontalTitleGap: 12,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      iconColor: colors.primary,
      selectedColor: colors.onPrimaryContainer,
      selectedTileColor: colors.primaryContainer,
    ),
    chipTheme: ChipThemeData(
      selectedColor: colors.primaryContainer,
      backgroundColor: colors.surface,
      checkmarkColor: colors.onPrimaryContainer,
      shape: componentShape,
      side: BorderSide(color: colors.outline),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(borderRadius: LedgerStyle.radius),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surface,
      shape: panelShape,
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant, thickness: 1),
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarThemeData(
      backgroundColor: background,
      foregroundColor: colors.onSurface,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
      scrolledUnderElevation: 0,
      systemOverlayStyle:
          (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: colors.surface,
                systemNavigationBarIconBrightness: dark
                    ? Brightness.light
                    : Brightness.dark,
              ),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: panelShape,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.primaryContainer,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? colors.primary
              : colors.onSurfaceVariant,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          fontSize: 13,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
      errorBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: colors.error),
      ),
      focusedErrorBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: colors.error, width: 3),
      ),
      errorMaxLines: 4,
      filled: true,
      fillColor: colors.surface,
    ),
  );
}
