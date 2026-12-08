import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/time_utils.dart';
import '../../../providers/providers.dart';
import '../../widgets/app_controls.dart';

/// Sheet listing the days that have data, plus a calendar for any other date.
Future<void> showDayPicker(BuildContext context) {
  return showAppSheet<void>(context, (ctx) => const _DayPickerSheet());
}

class _DayPickerSheet extends ConsumerWidget {
  const _DayPickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(daysWithEventsProvider).value ?? const <int>[];
    final selected = ref.watch(selectedDayProvider);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Text('Choose a day', style: AppText.display(22)),
        const SizedBox(height: 14),
        if (days.isEmpty) Text('No days with data yet.', style: AppText.body(14, color: AppColors.body)),
        for (final d in days.take(30))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(TimeUtils.longDay(TimeUtils.toDate(d)), style: AppText.body(14.5, weight: FontWeight.w600)),
            trailing: TimeUtils.sameDay(TimeUtils.toDate(d), selected) ? const Icon(Icons.check_rounded, color: AppColors.teal) : null,
            onTap: () {
              ref.read(selectedDayProvider.notifier).set(TimeUtils.toDate(d));
              Navigator.of(context).pop();
            },
          ),
        const SizedBox(height: 8),
        PillButton(
          label: 'Pick another date',
          icon: Icons.calendar_month_rounded,
          outlined: true,
          onTap: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(
              context: context,
              initialDate: selected.isAfter(now) ? now : selected,
              firstDate: DateTime(now.year - 3),
              lastDate: DateTime(now.year, now.month, now.day + 1),
            );
            if (picked != null) {
              ref.read(selectedDayProvider.notifier).set(picked);
              if (context.mounted) Navigator.of(context).pop();
            }
          },
        ),
      ],
    );
  }
}
