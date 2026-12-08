import 'package:flutter/painting.dart';

import '../models/enums.dart';

/// Palette taken from the design: black stage, coral / blue / teal cards, pale blue canvas.
abstract final class AppColors {
  static const Color black = Color(0xFF000000);
  static const Color ink = Color(0xFF0B0B0F);
  static const Color white = Color(0xFFFFFFFF);

  static const Color teal = Color(0xFF00A894);
  static const Color coral = Color(0xFFFF7E56);
  static const Color blue = Color(0xFF0081C8);

  static const Color canvas = Color(0xFFF2F8FD);
  static const Color sheet = Color(0xFFFCFCFD);
  static const Color tile = Color(0xFFF2F3F5);
  static const Color line = Color(0xFFE3E7EC);
  static const Color mute = Color(0xFF8A919B);
  static const Color body = Color(0xFF3A3F47);

  static const Color amber = Color(0xFFF5A623);
  static const Color danger = Color(0xFFE5484D);

  static Color forDomain(LifeDomain d) => switch (d) {
        LifeDomain.work => coral,
        LifeDomain.moves => blue,
        LifeDomain.body => teal,
      };

  /// Provenance colours: what kind of claim is this?
  static Color forProvenance(Provenance p) => switch (p) {
        Provenance.observed => ink,
        Provenance.inferred => blue,
        Provenance.selfReported => teal,
        Provenance.contested => amber,
        Provenance.planned => mute,
      };

  static Color forBand(Band b) => switch (b) {
        Band.strong => teal,
        Band.likely => blue,
        Band.weak => amber,
        Band.hidden => mute,
      };
}
