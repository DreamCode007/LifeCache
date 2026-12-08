import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../widgets/dock_bar.dart';
import 'advisors/advisors_screen.dart';
import 'ask/ask_screen.dart';
import 'more/more_screen.dart';
import 'timeline/timeline_screen.dart';
import 'today/today_screen.dart';

/// Tab index of each destination (used by "go to Ask" shortcuts).
abstract final class Tabs {
  static const int today = 0;
  static const int timeline = 1;
  static const int ask = 2;
  static const int advisors = 3;
  static const int more = 4;
}

class TabController2 extends Notifier<int> {
  @override
  int build() => Tabs.today;

  void go(int i) => state = i;
}

final tabProvider = NotifierProvider<TabController2, int>(TabController2.new);

class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  static const List<DockItem> _items = [
    DockItem(Icons.grid_view_rounded, 'Today'),
    DockItem(Icons.timeline_rounded, 'Timeline'),
    DockItem(Icons.auto_awesome_rounded, 'Ask'),
    DockItem(Icons.groups_2_rounded, 'Advisors'),
    DockItem(Icons.tune_rounded, 'More'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(tabProvider);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          IndexedStack(
            index: index,
            children: const [
              TodayScreen(),
              TimelineScreen(),
              AskScreen(),
              AdvisorsScreen(),
              MoreScreen(),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12 + bottom,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.ink.withValues(alpha: 0.18),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: DockBar(
                items: _items,
                index: index,
                onSelect: (i) => ref.read(tabProvider.notifier).go(i),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
