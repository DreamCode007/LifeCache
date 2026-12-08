import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_text.dart';

abstract final class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.blue, brightness: Brightness.light).copyWith(
      primary: AppColors.ink,
      onPrimary: AppColors.white,
      secondary: AppColors.coral,
      tertiary: AppColors.teal,
      surface: AppColors.sheet,
      onSurface: AppColors.ink,
      error: AppColors.danger,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.canvas,
      canvasColor: AppColors.canvas,
      splashFactory: InkRipple.splashFactory,
      textTheme: TextTheme(
        bodyLarge: AppText.body(16),
        bodyMedium: AppText.body(14),
        bodySmall: AppText.body(12, color: AppColors.mute),
        titleLarge: AppText.display(24),
        titleMedium: AppText.body(16, weight: FontWeight.w700),
        labelLarge: AppText.body(14, weight: FontWeight.w700),
      ),
      iconTheme: const IconThemeData(color: AppColors.ink),
      dividerColor: AppColors.line,
    );
  }
}
