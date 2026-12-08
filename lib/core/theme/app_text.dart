import 'package:flutter/painting.dart';

import 'app_colors.dart';

/// Typography. The display face in the design is a wide, heavy grotesque; bundle a font such as
/// "Syne" under the family name below (see the pubspec snippet in the README). When it is missing
/// the platform default is used, so nothing breaks.
abstract final class AppText {
  static const String displayFamily = 'Syne';
  static const String bodyFamily = 'Inter';
  static const List<String> fallback = ['Roboto', 'Helvetica', 'Arial'];

  static TextStyle display(double size, {Color color = AppColors.ink, double height = 1.05}) => TextStyle(
        fontFamily: displayFamily,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: FontWeight.w800,
        letterSpacing: size * 0.02,
        height: height,
        color: color,
      );

  static TextStyle body(double size, {Color color = AppColors.ink, FontWeight weight = FontWeight.w500, double height = 1.35}) =>
      TextStyle(
        fontFamily: bodyFamily,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weight,
        height: height,
        color: color,
      );

  static TextStyle mono(double size, {Color color = AppColors.mute}) => TextStyle(
        fontFamily: bodyFamily,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: color,
      );

  static TextStyle label(double size, {Color color = AppColors.mute}) => TextStyle(
        fontFamily: bodyFamily,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: color,
      );
}
