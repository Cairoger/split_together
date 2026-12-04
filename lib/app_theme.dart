import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

abstract final class LedgerStyle {
  static const brand = Color(0xFF145A42);
  static const radius = BorderRadius.all(Radius.circular(16));
  static const fieldRadius = BorderRadius.all(Radius.circular(12));
  static const pagePadding = EdgeInsets.fromLTRB(16, 8, 16, 28);
  static const inset = EdgeInsets.all(16);
  static const touchTarget = Size(48, 48);
}

final lightTheme = _buildTheme(Brightness.light);
final darkTheme = _buildTheme(Brightness.dark);

ThemeData _buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xFF101A17) : const Color(0xFFF6F8F7);
  final primary = dark ? const Color(0xFF71DFB9) : LedgerStyle.brand;
  final colors = ColorScheme.fromSeed(
    seedColor: LedgerStyle.brand,
    brightness: brightness,
    primary: primary,
    onPrimary: dark ? const Color(0xFF10392C) : Colors.white,
    surface: dark ? const Color(0xFF192823) : Colors.white,
    onSurface: dark ? const Color(0xFFE6F2EC) : const Color(0xFF183C31),
    onSurfaceVariant: dark ? const Color(0xFFB4C9BE) : const Color(0xFF52675F),
    error: dark ? const Color(0xFFFFAAA2) : const Color(0xFFA13632),
    onError: dark ? const Color(0xFF5A1917) : Colors.white,
    outlineVariant: dark ? const Color(0xFF364A41) : const Color(0xFFDDE7E1),
    primaryContainer: dark ? const Color(0xFF244B3D) : const Color(0xFFE2F1E9),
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
    colorScheme: colors,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: LedgerStyle.touchTarget,
        shape: componentShape,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ).copyWith(side: focusSide),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: LedgerStyle.touchTarget,
        shape: componentShape,
      ).copyWith(side: focusSide),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: LedgerStyle.touchTarget,
        shape: componentShape,
      ).copyWith(side: focusSide),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: LedgerStyle.touchTarget),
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
