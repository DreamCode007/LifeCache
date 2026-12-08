import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../companion/advisors/advisor.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../providers/controllers.dart';
import '../../navigation.dart';
import '../../widgets/advisor_style.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/citation_text.dart';

class BoardroomScreen extends ConsumerStatefulWidget {
  const BoardroomScreen({super.key});

  @override
  ConsumerState<BoardroomScreen> createState() => _BoardroomScreenState();
}

class _BoardroomScreenState extends ConsumerState<BoardroomScreen> {
  final TextEditingController _c = TextEditingController();
  final Set<AdvisorId> _picked = {AdvisorId.work, AdvisorId.bodyEnergy};

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(boardroomProvider.notifier).reset());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _toggle(AdvisorId a) {
    setState(() {
      if (_picked.contains(a)) {
        if (_picked.length > 2) _picked.remove(a);
      } else if (_picked.length < 3) {
        _picked.add(a);
      } else {
        showToast(context, 'Choose two or three advisors.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(boardroomProvider);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: RoundIconButton(icon: Icons.arrow_back_rounded, color: Colors.transparent, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
        title: Text('BOARDROOM', style: AppText.display(20)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 40 + bottom),
        children: [
          Text('Put a decision to two or three lenses at once.', style: AppText.body(13.5, color: AppColors.body)),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in AdvisorId.values)
              GestureDetector(
                onTap: () => _toggle(a),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: _picked.contains(a) ? a.color : AppColors.white,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(a.icon, size: 16, color: _picked.contains(a) ? (a == AdvisorId.bodyEnergy ? AppColors.ink : AppColors.white) : AppColors.body),
                    const SizedBox(width: 6),
                    Text(a.shortName, style: AppText.body(13, weight: FontWeight.w700, color: _picked.contains(a) ? (a == AdvisorId.bodyEnergy ? AppColors.ink : AppColors.white) : AppColors.body, height: 1.1)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 14),
          AppTextField(controller: _c, hint: 'What are you deciding?', maxLines: 3, minLines: 2),
          const SizedBox(height: 12),
          PillButton(
            label: 'Deliberate',
            icon: Icons.groups_2_rounded,
            busy: st.loading,
            onTap: () => ref.read(boardroomProvider.notifier).run(_c.text, _picked.toList()),
          ),
          if (st.error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Cloud unavailable (${st.error}). Showing the on-device view.', style: AppText.body(12.5, color: AppColors.danger))),
          if (st.local != null) ..._result(st),
        ],
      ),
    );
  }

  List<Widget> _result(BoardroomState st) {
    final local = st.local!;
    final cloud = st.cloud;
    final out = <Widget>[const SectionHeader('Perspectives')];
    for (var i = 0; i < local.perspectives.length; i++) {
      final p = local.perspectives[i];
      BoardroomPerspectiveText? cloudText;
      if (cloud != null) {
        for (final cp in cloud.perspectives) {
          if (cp.advisorId == p.advisor.wire) cloudText = BoardroomPerspectiveText(cp.text);
        }
      }
      out.add(Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(width: 30, height: 30, decoration: BoxDecoration(color: p.advisor.color, shape: BoxShape.circle), child: Icon(p.advisor.icon, size: 16, color: p.advisor == AdvisorId.bodyEnergy ? AppColors.ink : AppColors.white)),
              const SizedBox(width: 10),
              Text(p.advisor.title, style: AppText.body(14.5, weight: FontWeight.w800)),
            ]),
            const SizedBox(height: 10),
            if (cloudText != null)
              CitationText(text: cloudText.text, onCite: (_, id) => Nav.openEvent(context, id), style: AppText.body(14, height: 1.45))
            else if (p.lines.isEmpty)
              Text('No evidence for this lens on that day.', style: AppText.body(13.5, color: AppColors.mute))
            else
              for (final l in p.lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 7, right: 8), child: Container(width: 5, height: 5, decoration: BoxDecoration(color: p.advisor.color == AppColors.amber ? AppColors.amber : p.advisor.color, shape: BoxShape.circle))),
                    Expanded(child: Text(l.text, style: AppText.body(14, height: 1.4))),
                  ]),
                ),
          ],
        ),
      ));
    }
    out.add(const SectionHeader('Where they meet'));
    out.add(Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.black, borderRadius: BorderRadius.circular(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (cloud?.consensus != null && cloud!.consensus!.text.isNotEmpty)
            CitationText(
              text: cloud.consensus!.text,
              onCite: (_, id) => Nav.openEvent(context, id),
              style: AppText.body(14.5, color: AppColors.white, height: 1.45),
            )
          else
            for (final l in local.consensus)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(l.text, style: AppText.body(14.5, color: AppColors.white, height: 1.45))),
          const SizedBox(height: 12),
          Text('THE TRADE-OFF', style: AppText.label(10.5, color: AppColors.coral)),
          const SizedBox(height: 4),
          Text(local.tradeOff, style: AppText.body(14, color: AppColors.white, weight: FontWeight.w700)),
          const SizedBox(height: 10),
          Text(cloud != null ? 'Phrased by your server, checked against the evidence.' : 'Built on this device from your evidence.', style: AppText.body(11.5, color: AppColors.white.withValues(alpha: 0.6))),
        ],
      ),
    ));
    return out;
  }
}

class BoardroomPerspectiveText {
  const BoardroomPerspectiveText(this.text);
  final String text;
}
