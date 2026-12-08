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

class AdvisorChatScreen extends ConsumerStatefulWidget {
  const AdvisorChatScreen({super.key, required this.advisor});
  final AdvisorId advisor;

  @override
  ConsumerState<AdvisorChatScreen> createState() => _AdvisorChatScreenState();
}

class _AdvisorChatScreenState extends ConsumerState<AdvisorChatScreen> {
  final TextEditingController _c = TextEditingController();
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(advisorChatProvider.notifier).open(widget.advisor));
  }

  @override
  void dispose() {
    _c.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(String text) {
    if (text.trim().isEmpty) return;
    _c.clear();
    ref.read(advisorChatProvider.notifier).send(text);
    Future.delayed(const Duration(milliseconds: 250), () {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent + 200, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.advisor;
    final st = ref.watch(advisorChatProvider);
    final bubbles = st.advisor == a ? st.bubbles : const <ChatBubble>[];
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;
    final onColor = a == AdvisorId.bodyEnergy ? AppColors.ink : AppColors.white;
    return Scaffold(
      backgroundColor: a.color,
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, top + 8, 20, 18),
            child: Row(
              children: [
                RoundIconButton(icon: Icons.arrow_back_rounded, color: Colors.transparent, iconColor: onColor, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.title.toUpperCase(), style: AppText.display(20, color: onColor)),
                    Text(a.lens, style: AppText.body(13, color: onColor.withValues(alpha: 0.85))),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: AppColors.white.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(20)),
                  child: Text(st.mode == 'cloud' ? 'Cloud' : 'On device', style: AppText.body(11, weight: FontWeight.w800, height: 1.1)),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              decoration: const BoxDecoration(color: AppColors.sheet, borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                      children: [
                        if (bubbles.isEmpty) ...[
                          Text('Start with a question', style: AppText.display(18)),
                          const SizedBox(height: 10),
                          for (final q in a.starters)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: AppColors.tile,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => _send(q),
                                  child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [Expanded(child: Text(q, style: AppText.body(14, weight: FontWeight.w600))), const Icon(Icons.north_east_rounded, size: 16)])),
                                ),
                              ),
                            ),
                        ],
                        for (final b in bubbles) _bubble(b),
                        if (st.streaming) const Padding(padding: EdgeInsets.all(12), child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink)))),
                        if (st.error != null)
                          Padding(padding: const EdgeInsets.only(top: 8), child: Text(st.error!, style: AppText.body(12.5, color: AppColors.danger))),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(14, 6, 14, 12 + (MediaQuery.of(context).viewInsets.bottom > 0 ? 0 : bottom)),
                    child: Row(children: [
                      Expanded(child: AppTextField(controller: _c, hint: 'Ask ${a.shortName}…', onSubmitted: _send, textInputAction: TextInputAction.send)),
                      const SizedBox(width: 8),
                      RoundIconButton(icon: Icons.arrow_upward_rounded, color: AppColors.ink, iconColor: AppColors.white, size: 48, tooltip: 'Send', onTap: st.streaming ? null : () => _send(_c.text)),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(ChatBubble b) {
    if (b.fromUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomLeft: Radius.circular(20), bottomRight: Radius.circular(6)),
          ),
          child: Text(b.text, style: AppText.body(14.5, color: AppColors.white, weight: FontWeight.w600)),
        ),
      );
    }
    if (b.notice) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10, right: 24),
        child: Text(b.text, style: AppText.body(12, color: AppColors.mute, weight: FontWeight.w600)),
      );
    }
    final text = LedgerCitations.strip(b.text);
    final hasInline = b.text.contains('[E:') || b.text.contains('[S:') || b.text.contains('[I:');
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10, right: 32),
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(
          color: AppColors.tile,
          borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomLeft: Radius.circular(6), bottomRight: Radius.circular(20)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasInline)
              CitationText(text: b.text, style: AppText.body(14.5, height: 1.45), onCite: (p, id) => Nav.openEvent(context, id))
            else
              Text(text, style: AppText.body(14.5, height: 1.45)),
            if (b.citedIds.isNotEmpty && !hasInline) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final id in b.citedIds.take(4))
                  GestureDetector(
                    onTap: () => Nav.openEvent(context, id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: AppColors.teal.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.link_rounded, size: 12, color: AppColors.teal),
                        const SizedBox(width: 3),
                        Text('Evidence', style: AppText.body(10.5, weight: FontWeight.w800, color: AppColors.teal, height: 1.1)),
                      ]),
                    ),
                  ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}
