import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../providers/providers.dart';
import '../../navigation.dart';
import 'journal_screen.dart';
import 'memory_screen.dart';
import 'privacy_screen.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final cloud = ref.watch(settingsProvider).cloudEnabled;
    Widget tile(Color color, IconData icon, String title, String subtitle, Widget screen) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GestureDetector(
            onTap: () => Nav.push<void>(context, screen),
            child: Container(
              height: 112,
              padding: const EdgeInsets.fromLTRB(22, 16, 16, 16),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(28)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(title.toUpperCase(), style: AppText.display(24, color: AppColors.white)),
                    const SizedBox(height: 4),
                    Text(subtitle, style: AppText.body(13.5, color: AppColors.white.withValues(alpha: 0.88))),
                  ]),
                ),
                Icon(icon, size: 40, color: AppColors.white),
              ]),
            ),
          ),
        );
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 110 + bottom),
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 14), child: Text('MORE', style: AppText.display(28))),
          tile(AppColors.coral, Icons.edit_note_rounded, 'Journal', 'Your words are evidence, labelled as yours', const JournalScreen()),
          tile(AppColors.blue, Icons.psychology_alt_rounded, 'Memory', 'What I may remember. You decide.', const MemoryScreen()),
          tile(AppColors.teal, Icons.lock_rounded, 'Privacy', cloud ? 'Cloud mode is on. Sources, sync and deletion.' : 'Local only. Sources, deletion and export.', const PrivacyScreen()),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              'LifeCache reconstructs your day on this device. Observed, inferred and self-reported are always kept apart, and every claim names its evidence.',
              style: AppText.body(12.5, color: AppColors.mute, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}
