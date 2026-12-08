import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../companion/advisors/advisor.dart';
import '../../../companion/sessions/session_engine.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../navigation.dart';
import '../../widgets/advisor_style.dart';
import '../../widgets/app_controls.dart';
import 'advisor_chat_screen.dart';
import 'boardroom_screen.dart';
import 'session_screen.dart';

class AdvisorsScreen extends ConsumerWidget {
  const AdvisorsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 110 + bottom),
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('ADVISORS', style: AppText.display(28))),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('Five lenses on the same verified evidence. They explain; they never invent.', style: AppText.body(13.5, color: AppColors.body)),
          ),
          const _Orbit(),
          const SizedBox(height: 4),
          Center(
            child: PillButton(
              label: 'Convene the board',
              icon: Icons.groups_2_rounded,
              onTap: () => Nav.push<void>(context, const BoardroomScreen()),
            ),
          ),
          const SectionHeader('Guided sessions'),
          for (final t in SessionType.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => Nav.push<void>(context, SessionScreen(type: t)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(14)),
                        child: Icon(switch (t) {
                          SessionType.morningPrep => Icons.wb_twilight_rounded,
                          SessionType.eveningDebrief => Icons.nights_stay_rounded,
                          SessionType.decisionUnpack => Icons.alt_route_rounded,
                        }, color: AppColors.white, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t.title, style: AppText.body(15, weight: FontWeight.w700)),
                          Text(t.subtitle, style: AppText.body(12.5, color: AppColors.body)),
                        ]),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.mute),
                    ]),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Orbit extends StatelessWidget {
  const _Orbit();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 340,
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final cx = w / 2;
        const cy = 170.0;
        final radius = math.min(w / 2 - 52, 122.0);
        const size = 76.0;
        final children = <Widget>[
          Positioned(
            left: cx - radius,
            top: cy - radius,
            child: Container(
              width: radius * 2,
              height: radius * 2,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.line, width: 1.5)),
            ),
          ),
          Positioned(
            left: cx - 44,
            top: cy - 44,
            child: GestureDetector(
              onTap: () => Nav.push<void>(context, const BoardroomScreen()),
              child: Container(
                width: 88,
                height: 88,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: AppColors.black, shape: BoxShape.circle),
                child: Text('BOARD', style: AppText.display(15, color: AppColors.white)),
              ),
            ),
          ),
        ];
        final all = AdvisorId.values;
        for (var i = 0; i < all.length; i++) {
          final a = all[i];
          final angle = -math.pi / 2 + i * 2 * math.pi / all.length;
          final x = cx + radius * math.cos(angle) - size / 2;
          final y = cy + radius * math.sin(angle) - size / 2;
          children.add(Positioned(
            left: x,
            top: y,
            child: GestureDetector(
              onTap: () => Nav.push<void>(context, AdvisorChatScreen(advisor: a)),
              child: SizedBox(
                width: size,
                child: Column(children: [
                  Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(color: a.color, shape: BoxShape.circle),
                    child: Icon(a.icon, color: a == AdvisorId.bodyEnergy ? AppColors.ink : AppColors.white, size: 32),
                  ),
                  const SizedBox(height: 4),
                  Text(a.shortName, style: AppText.body(12, weight: FontWeight.w800), textAlign: TextAlign.center),
                ]),
              ),
            ),
          ));
        }
        return Stack(children: children);
      }),
    );
  }
}
