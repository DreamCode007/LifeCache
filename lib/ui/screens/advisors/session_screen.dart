import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../companion/sessions/session_engine.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../providers/controllers.dart';
import '../../widgets/app_controls.dart';

class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key, required this.type});
  final SessionType type;

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  final TextEditingController _c = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(sessionProvider.notifier).start(widget.type));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _send() {
    final t = _c.text;
    if (t.trim().isEmpty) return;
    _c.clear();
    ref.read(sessionProvider.notifier).send(t);
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(sessionProvider);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: RoundIconButton(icon: Icons.close_rounded, color: Colors.transparent, tooltip: 'Close', onTap: () => Navigator.of(context).maybePop()),
        title: Text(widget.type.title.toUpperCase(), style: AppText.display(18)),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                for (final l in st.lines) _line(l),
                if (st.busy) const Padding(padding: EdgeInsets.all(10), child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink)))),
                if (st.error != null) Text(st.error!, style: AppText.body(12.5, color: AppColors.danger)),
                if (st.complete)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: AppColors.teal.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                      child: Row(children: [
                        const Icon(Icons.check_circle_rounded, color: AppColors.teal),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            st.applied > 0 ? 'Done. Your answers updated your timeline.' : 'Done.',
                            style: AppText.body(14, weight: FontWeight.w700),
                          ),
                        ),
                        PillButton(label: 'Close', dense: true, onTap: () => Navigator.of(context).maybePop()),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          if (!st.complete)
            Padding(
              padding: EdgeInsets.fromLTRB(14, 6, 14, 12 + (MediaQuery.of(context).viewInsets.bottom > 0 ? 0 : bottom)),
              child: Row(children: [
                Expanded(child: AppTextField(controller: _c, hint: 'Your answer…', onSubmitted: (_) => _send(), textInputAction: TextInputAction.send, fill: AppColors.white)),
                const SizedBox(width: 8),
                RoundIconButton(icon: Icons.arrow_upward_rounded, color: AppColors.ink, iconColor: AppColors.white, size: 48, tooltip: 'Send', onTap: st.busy ? null : _send),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _line(SessionLine l) {
    if (l.fromUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomLeft: Radius.circular(20), bottomRight: Radius.circular(6)),
          ),
          child: Text(l.text, style: AppText.body(14.5, color: AppColors.white, weight: FontWeight.w600)),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10, right: 40),
        padding: const EdgeInsets.all(16),
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomLeft: Radius.circular(6), bottomRight: Radius.circular(20)),
        ),
        child: Text(l.text, style: AppText.body(14.5, height: 1.45)),
      ),
    );
  }
}
