import 'package:flutter/material.dart';

import '../../shared/widgets/app_message.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_type.dart';
import 'glass.dart';

class AppTheme {
  AppTheme._();

  /// Flutter's own fifteen text styles, folded into the app's four sizes, so
  /// text that sets no size of its own is on the scale too.
  static TextTheme _fourSizes(TextTheme t) {
    TextStyle? at(TextStyle? s, double size) => s?.copyWith(fontSize: size);
    return t.copyWith(
      displayLarge: at(t.displayLarge, AppType.display),
      displayMedium: at(t.displayMedium, AppType.display),
      displaySmall: at(t.displaySmall, AppType.display),
      headlineLarge: at(t.headlineLarge, AppType.display),
      headlineMedium: at(t.headlineMedium, AppType.display),
      headlineSmall: at(t.headlineSmall, AppType.display),
      titleLarge: at(t.titleLarge, AppType.title),
      titleMedium: at(t.titleMedium, AppType.body),
      titleSmall: at(t.titleSmall, AppType.body),
      bodyLarge: at(t.bodyLarge, AppType.body),
      bodyMedium: at(t.bodyMedium, AppType.body),
      bodySmall: at(t.bodySmall, AppType.small),
      labelLarge: at(t.labelLarge, AppType.body),
      labelMedium: at(t.labelMedium, AppType.small),
      labelSmall: at(t.labelSmall, AppType.small),
    );
  }

  static ThemeData light() {
    final textTheme = _fourSizes(
      GoogleFonts.plusJakartaSansTextTheme(),
    ).apply(bodyColor: AppColors.ink, displayColor: AppColors.ink);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.mist,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.plum,
        primary: AppColors.plum,
        secondary: AppColors.orange,
        surface: AppColors.white,
        error: AppColors.danger,
        // Chosen chips and segments: a plum tint, not the seed's pink.
        secondaryContainer: const Color(0xFFEBDDE9),
        onSecondaryContainer: AppColors.plumDark,
      ),
      textTheme: textTheme,
      fontFamily: GoogleFonts.plusJakartaSans().fontFamily,
      splashFactory: InkSparkle.splashFactory,
      cardTheme: CardThemeData(
        color: Glass.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: const BorderSide(color: Glass.rim, width: 1.5),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        // A shade off the white panel, so a field looks like one.
        fillColor: AppColors.mist,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: Glass.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: Glass.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: AppColors.plum, width: 1.6),
        ),
        labelStyle: const TextStyle(
          color: AppColors.slate,
          fontSize: AppType.small,
        ),
        hintStyle: const TextStyle(
          color: AppColors.slate,
          fontSize: AppType.body,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.plum,
          foregroundColor: AppColors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: AppType.body,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.plum,
          side: const BorderSide(color: Glass.line),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: AppType.body,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.plum,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: AppType.body,
          ),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.line,
        space: 1,
        thickness: 1,
      ),
      snackBarTheme: appSnackBarTheme,
      // One look for every dialog: near-white glass, 24 px corners, a bold title and
      // the buttons bottom-right with the same padding.
      // Date pickers get the same plum title bar as every other popup.
      datePickerTheme: const DatePickerThemeData(
        backgroundColor: Glass.sheet,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: AppColors.plum,
        headerForegroundColor: AppColors.white,
        rangePickerBackgroundColor: AppColors.white,
        rangePickerHeaderBackgroundColor: AppColors.plum,
        rangePickerHeaderForegroundColor: AppColors.white,
      ),
      dialogTheme: DialogThemeData(
        // Rounds off the plum title bar with the dialog's own corners.
        clipBehavior: Clip.antiAlias,
        backgroundColor: Glass.sheet,
        barrierColor: const Color(0x52240F22),
        shadowColor: const Color(0x665E1654),
        surfaceTintColor: Colors.transparent,
        elevation: 24,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: const BorderSide(color: Glass.rim, width: 1.5),
        ),
        titleTextStyle: const TextStyle(
          fontSize: AppType.title,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
          letterSpacing: -0.2,
        ),
        contentTextStyle: const TextStyle(
          fontSize: AppType.body,
          height: 1.45,
          color: AppColors.ink,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      ),
      dataTableTheme: const DataTableThemeData(
        headingRowHeight: 48,
        dataRowMinHeight: 48,
        dataRowMaxHeight: 56,
        columnSpacing: 24,
      ),
    );
  }
}
