import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/timeline.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/time_utils.dart';
import '../../../providers/controllers.dart';
import '../../../query/query_engine.dart';
import '../../navigation.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/citation_text.dart';
import '../../widgets/timeline_tile.dart';

class AskScreen extends ConsumerStatefulWidget {
  const AskScreen({super.key});

  @override
  ConsumerState<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends ConsumerState<AskScreen> {
  final TextEditingController _c = TextEditingController();

  static const List<String> _starters = [
    'What happened during my presentation last Thursday?',
    'Where was I between 9 and 11 am last Thursday?',
    'When did I arrive at campus?',
    'What did I share last Thursday?',
  ];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit(String q) {
    FocusScope.of(context).unfocus();
    _c.text = q;
    ref.read(askProvider.notifier).ask(q);
  }

  Map<String, String> _idToEvent(AssembledWindow w) {
    final m = <String, String>{};
    for (final n in w.nodes) {
      final target = n.eventId;
      if (target == null) continue;
      m[n.id] = target;
      for (final e in n.evidenceIds) {
        m.putIfAbsent(e, () => target);
      }
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(askProvider);
    final insets = MediaQuery.of(context).viewInsets.bottom;
    final safeBottom = MediaQuery.of(context).padding.bottom;
    final inputBottom = insets > 0 ? insets + 8 : 92 + safeBottom;
    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          Positioned.fill(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 14, 16, inputBottom + 80),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: Text('ASK', style: AppText.display(28)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
                  child: Text('Ask about your day. Every claim in an answer names the evidence behind it.', style: AppText.body(13.5, color: AppColors.body)),
                ),
                if (s.result == null && !s.loading) ..._idle(s),
                if (s.question.isNotEmpty && (s.result != null || s.loading)) _questionBubble(s.question),
                if (s.loading) const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator(color: AppColors.ink))),
                if (s.error != null) _message(s.error!),
                if (s.result != null) ..._result(s),
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: inputBottom,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(28),
                boxShadow: [BoxShadow(color: AppColors.ink.withValues(alpha: 0.10), blurRadius: 20, offset: const Offset(0, 6))],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: AppTextField(
                        controller: _c,
                        hint: 'Ask about your day…',
                        fill: AppColors.white,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _submit,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: RoundIconButton(icon: Icons.arrow_upward_rounded, color: AppColors.ink, iconColor: AppColors.white, size: 44, tooltip: 'Ask', onTap: () => _submit(_c.text)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _idle(AskState s) => [
        const SectionHeader('Try asking'),
        for (final q in _starters)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _submit(q),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    const Icon(Icons.north_east_rounded, size: 16, color: AppColors.coral),
                    const SizedBox(width: 10),
                    Expanded(child: Text(q, style: AppText.body(14, weight: FontWeight.w600))),
                  ]),
                ),
              ),
            ),
          ),
        if (s.history.isNotEmpty) ...[
          const SectionHeader('Recent'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final h in s.history.take(5))
              ActionChip(
                label: Text(h.length > 34 ? '${h.substring(0, 32)}…' : h, style: AppText.body(12.5, weight: FontWeight.w600)),
                backgroundColor: AppColors.white,
                side: BorderSide.none,
                onPressed: () => _submit(h),
              ),
          ]),
        ],
      ];

  Widget _questionBubble(String q) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 40),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomLeft: Radius.circular(20), bottomRight: Radius.circular(6)),
          ),
          child: Text(q, style: AppText.body(14.5, color: AppColors.white, weight: FontWeight.w600)),
        ),
      );

  Widget _message(String text) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: AppText.body(14.5, color: AppColors.body)),
      );

  List<Widget> _result(AskState s) {
    final r = s.result!;
    final w = r.window;
    switch (r.mode) {
      case AskMode.empty:
        return [_message(r.emptyReason.isEmpty ? "I don't have enough verified evidence to answer that." : r.emptyReason)];
      case AskMode.ambiguous:
        return [
          _message('That could mean a few things. Which did you mean?'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in r.candidates)
              ActionChip(
                avatar: const Icon(Icons.bolt_rounded, size: 16, color: AppColors.coral),
                label: Text('${c.event.label} · ${TimeUtils.hhmm(c.event.tStart)}', style: AppText.body(13, weight: FontWeight.w700)),
                backgroundColor: AppColors.white,
                side: BorderSide.none,
                onPressed: () => ref.read(askProvider.notifier).pick(c.event.id),
              ),
          ]),
        ];
      case AskMode.grounded:
      case AskMode.window:
        if (w == null || w.isEmpty) return [_message('Nothing was recorded for that.')];
        final nar = s.narration;
        final idMap = _idToEvent(w);
        return [
          if (r.time != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                const Icon(Icons.schedule_rounded, size: 15, color: AppColors.blue),
                const SizedBox(width: 6),
                Text('Understood as: ${r.time!.label}', style: AppText.body(12.5, color: AppColors.blue, weight: FontWeight.w700)),
              ]),
            ),
          if (nar != null)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(24)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CitationText(
                    text: nar.text,
                    onCite: (prefix, id) {
                      final target = idMap[id];
                      if (target != null) Nav.openEvent(context, target);
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    const Icon(Icons.verified_user_rounded, size: 16, color: AppColors.teal),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        nar.mode == 'cloud'
                            ? 'Phrased by your server. Every sentence checked on this device${nar.rejectedCount > 0 ? ' (${nar.rejectedCount} removed)' : ''}.'
                            : 'Written on this device. Every sentence cites its evidence.',
                        style: AppText.body(11.5, color: AppColors.mute, weight: FontWeight.w600),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          const SectionHeader('Timeline'),
          for (var i = 0; i < w.nodes.length; i++)
            TimelineRow(
              node: w.nodes[i],
              first: i == 0,
              last: i == w.nodes.length - 1,
              onTap: () {
                final id = w.nodes[i].eventId;
                if (id != null) Nav.openEvent(context, id);
              },
            ),
        ];
    }
  }
}
