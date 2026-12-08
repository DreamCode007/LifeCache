import 'package:flutter/material.dart';

import '../../companion/advisors/advisor.dart';
import '../../core/theme/app_colors.dart';

extension AdvisorStyle on AdvisorId {
  Color get color => switch (this) {
        AdvisorId.work => AppColors.coral,
        AdvisorId.relationships => AppColors.blue,
        AdvisorId.meaning => AppColors.teal,
        AdvisorId.bodyEnergy => AppColors.amber,
        AdvisorId.socialConfidence => AppColors.ink,
      };

  IconData get icon => switch (this) {
        AdvisorId.work => Icons.work_rounded,
        AdvisorId.relationships => Icons.favorite_rounded,
        AdvisorId.meaning => Icons.explore_rounded,
        AdvisorId.bodyEnergy => Icons.bolt_rounded,
        AdvisorId.socialConfidence => Icons.record_voice_over_rounded,
      };
}
