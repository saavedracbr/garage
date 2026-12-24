import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';

/// Typography helpers enforcing tabular numerals on all mileage, currency, and
/// date readouts for high legibility outdoors and in the workshop.
abstract final class AppTypography {
  static const List<FontFeature> tabularFeatures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextStyle tabular(TextStyle? base) {
    final TextStyle resolved = base ?? const TextStyle();
    return resolved.copyWith(fontFeatures: tabularFeatures);
  }
}

/// Adaptive Material 3 theme using the Rojo Señal accent (`#C62828` light /
/// `#EF5350` dark) and high-contrast semantic status colors.
abstract final class AppTheme {
  static const Color rojoSenalLight = Color(AppConstants.rojoSenalLightHex);
  static const Color rojoSenalDark = Color(AppConstants.rojoSenalDarkHex);
  static const Color lightSurface = Color(AppConstants.lightSurfaceHex);
  static const Color darkSurface = Color(AppConstants.darkSurfaceHex);
  static const Color darkCardSurface = Color(AppConstants.darkCardSurfaceHex);

  static ThemeData light() {
    final ColorScheme base = ColorScheme.fromSeed(
      seedColor: rojoSenalLight,
      brightness: Brightness.light,
    );
    final ColorScheme scheme = base.copyWith(
      primary: rojoSenalLight,
      onPrimary: const Color(AppConstants.onPrimaryLightHex),
      surface: lightSurface,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: lightSurface,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      appBarTheme: AppBarThemeData(
        backgroundColor: lightSurface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: rojoSenalLight.withValues(alpha: 0.14),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorColor: rojoSenalLight.withValues(alpha: 0.14),
        selectedIconTheme: const IconThemeData(color: rojoSenalLight),
      ),
    );
  }

  static ThemeData dark() {
    final ColorScheme base = ColorScheme.fromSeed(
      seedColor: rojoSenalDark,
      brightness: Brightness.dark,
    );
    final ColorScheme scheme = base.copyWith(
      primary: rojoSenalDark,
      onPrimary: const Color(AppConstants.onPrimaryDarkHex),
      surface: darkSurface,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: darkSurface,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      appBarTheme: AppBarThemeData(
        backgroundColor: darkSurface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: darkCardSurface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: darkCardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: darkCardSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: rojoSenalDark.withValues(alpha: 0.22),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorColor: rojoSenalDark.withValues(alpha: 0.22),
        selectedIconTheme: const IconThemeData(color: rojoSenalDark),
      ),
    );
  }

  static Color statusColor(MaintenanceStatus status, Brightness brightness) {
    final bool isDark = brightness == Brightness.dark;
    return switch (status) {
      MaintenanceStatus.overdue => Color(
        isDark
            ? AppConstants.statusOverdueDarkHex
            : AppConstants.statusOverdueLightHex,
      ),
      MaintenanceStatus.dueSoon => Color(
        isDark
            ? AppConstants.statusDueSoonDarkHex
            : AppConstants.statusDueSoonLightHex,
      ),
      MaintenanceStatus.ok => Color(
        isDark ? AppConstants.statusOkDarkHex : AppConstants.statusOkLightHex,
      ),
      MaintenanceStatus.uninitialized => Color(
        isDark
            ? AppConstants.statusUninitializedDarkHex
            : AppConstants.statusUninitializedLightHex,
      ),
      MaintenanceStatus.inactive => Color(
        isDark
            ? AppConstants.statusUninitializedDarkHex
            : AppConstants.statusUninitializedLightHex,
      ),
    };
  }

  static Color statusContainerColor(
    MaintenanceStatus status,
    Brightness brightness,
  ) {
    final Color foreground = statusColor(status, brightness);
    return foreground.withValues(
      alpha: brightness == Brightness.dark ? 0.20 : 0.11,
    );
  }

  static IconData statusIcon(MaintenanceStatus status) {
    return switch (status) {
      MaintenanceStatus.overdue => Icons.error_outline,
      MaintenanceStatus.dueSoon => Icons.schedule_outlined,
      MaintenanceStatus.ok => Icons.check_circle_outline,
      MaintenanceStatus.uninitialized => Icons.help_outline,
      MaintenanceStatus.inactive => Icons.pause_circle_outline,
    };
  }

  static Color criticalityColor(
    Criticality criticality,
    Brightness brightness,
  ) {
    final bool isDark = brightness == Brightness.dark;
    return switch (criticality) {
      Criticality.high => Color(
        isDark
            ? AppConstants.statusOverdueDarkHex
            : AppConstants.statusOverdueLightHex,
      ),
      Criticality.medium => Color(
        isDark
            ? AppConstants.statusDueSoonDarkHex
            : AppConstants.statusDueSoonLightHex,
      ),
      Criticality.low => Color(
        isDark ? AppConstants.statusOkDarkHex : AppConstants.statusOkLightHex,
      ),
    };
  }
}
