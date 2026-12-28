import 'package:material_ui/material_ui.dart';

import 'markdown_theme.dart';
import 'status_colors.dart';

const _radiusCard = 12.0;
const _radiusTile = 10.0;
const _radiusSheet = 16.0;
const _statusOk = Color(0xFF79D48A);

ThemeData fleetTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF6EA8FE),
    onPrimary: Color(0xFF0B1A33),
    primaryContainer: Color(0xFF1F3A66),
    onPrimaryContainer: Color(0xFFD6E4FF),
    secondary: Color(0xFF9BB5D8),
    onSecondary: Color(0xFF15253A),
    secondaryContainer: Color(0xFF2A3B52),
    onSecondaryContainer: Color(0xFFDCE7F7),
    tertiary: Color(0xFFE0B06B),
    onTertiary: Color(0xFF2B1E08),
    error: Color(0xFFF0718B),
    onError: Color(0xFF3A0A14),
    errorContainer: Color(0xFF5A1F2E),
    onErrorContainer: Color(0xFFFFD9DF),
    surface: Color(0xFF15161C),
    onSurface: Color(0xFFC9D0E3),
    surfaceContainerLowest: Color(0xFF101116),
    surfaceContainerLow: Color(0xFF1C1E27),
    surfaceContainer: Color(0xFF20222C),
    surfaceContainerHigh: Color(0xFF242836),
    surfaceContainerHighest: Color(0xFF2A2E3B),
    onSurfaceVariant: Color(0xFF828CA8),
    outline: Color(0xFF3D4356),
    outlineVariant: Color(0xFF272B38),
    inverseSurface: Color(0xFFC9D0E3),
    onInverseSurface: Color(0xFF1B1C23),
    inversePrimary: Color(0xFF1F5FBF),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Color(0xFF6EA8FE),
  );
  final base = ThemeData(brightness: Brightness.dark, colorScheme: scheme, visualDensity: VisualDensity.standard);
  final text = base.textTheme.copyWith(
    titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.55),
    bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 12.5, height: 1.45),
    labelSmall: base.textTheme.labelSmall?.copyWith(fontSize: 11),
  );
  final cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(_radiusCard),
    side: BorderSide(color: scheme.outlineVariant),
  );
  final flatBorder = RoundedRectangleBorder(borderRadius: BorderRadius.circular(_radiusTile));
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: CardThemeData(color: scheme.surfaceContainerLow, elevation: 0, margin: EdgeInsets.zero, shape: cardShape),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(
      shape: flatBorder,
      selectedColor: scheme.onSurface,
      selectedTileColor: scheme.surfaceContainerHigh,
      iconColor: scheme.onSurfaceVariant,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      indicatorColor: scheme.surfaceContainerHigh,
      selectedIconTheme: IconThemeData(color: scheme.primary),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      labelType: NavigationRailLabelType.all,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      shape: flatBorder,
      textStyle: text.bodyMedium,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titleTextStyle: text.titleMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(_radiusSheet))),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      collapsedIconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      collapsedTextColor: scheme.onSurface,
      shape: const Border(),
      collapsedShape: const Border(),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onInverseSurface),
      behavior: SnackBarBehavior.floating,
      shape: flatBorder,
    ),
    scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(scheme.outlineVariant)),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(6)),
      textStyle: text.bodySmall?.copyWith(color: scheme.onSurface),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: scheme.onSurfaceVariant)),
    extensions: [
      AppStatusColors(
        running: scheme.primary,
        pending: scheme.tertiary,
        ok: _statusOk,
        failed: scheme.error,
        muted: scheme.onSurfaceVariant,
      ),
      buildMarkdownTheme(scheme),
    ],
  );
}
