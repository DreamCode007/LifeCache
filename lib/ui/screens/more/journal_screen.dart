import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../companion/journal/journal_prompts.dart';
import '../../../core/models/graph.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/time_utils.dart';
import '../../../providers/providers.dart';
import '../../navigation.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/chips.dart';
import '../../../core/models/enums.dart';

const List<(String, String)> _moods = [
  ('energized', 'Energized'),
  ('reflective', 'Reflective'),
  ('strained', 'Strained'),
  ('calm', 'Calm'),
];

/// Quick note sheet. A note linked to an event also becomes evidence that supports that event.
Future<void> showAddNoteSheet(BuildContext context, {LifeEvent? event, String? prefix}) {
  return showAppSheet<void>(context, (ctx) => _NoteSheet(event: event, prefix: prefix));
}

class _NoteSheet extends ConsumerStatefulWidget {
  const _NoteSheet({this.event, this.prefix});
  final LifeEvent? event;
  final String? prefix;

  @override
  ConsumerState<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends ConsumerState<_NoteSheet> {
  final TextEditingController _c = TextEditingController();
  String? _mood;
  bool _saving = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _c.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    final full = widget.prefix != null && widget.event == null ? '${widget.prefix}: $text' : text;
    await ref.read(feedbackProvider).addJournal(full, event: widget.event, mood: _mood);
    ref.read(dataVersionProvider.notifier).bump();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(widget.event != null ? 'Add a note to "${widget.event!.label}"' : 'Add a note', style: AppText.display(20)),
        const SizedBox(height: 4),
        Text('Saved as self-reported. ${widget.event != null ? 'It will count as evidence for this moment.' : ''}', style: AppText.body(12.5, color: AppColors.mute)),
        const SizedBox(height: 14),
        AppTextField(controller: _c, hint: 'What happened, or how did it feel?', maxLines: 5, minLines: 3, autofocus: true),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in _moods)
            ChoiceChip(
              label: Text(m.$2, style: AppText.body(12.5, weight: FontWeight.w700, color: _mood == m.$1 ? AppColors.white : AppColors.body)),
              selected: _mood == m.$1,
              selectedColor: AppColors.ink,
              backgroundColor: AppColors.tile,
              showCheckmark: false,
              side: BorderSide.none,
              onSelected: (v) => setState(() => _mood = v ? m.$1 : null),
            ),
        ]),
        const SizedBox(height: 16),
        PillButton(label: 'Save note', busy: _saving, onTap: _save),
      ],
    );
  }
}

class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key});

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  final TextEditingController _c = TextEditingController();
  JournalPrompt? _prompt;
  String? _mood;
  bool _saving = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save(DayGraph g) async {
    final text = _c.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    final ev = _prompt?.eventId == null ? null : g.eventById(_prompt!.eventId!);
    await ref.read(feedbackProvider).addJournal(text, event: ev, mood: _mood);
    ref.read(dataVersionProvider.notifier).bump();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _prompt = null;
      _mood = null;
    });
    _c.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final graph = ref.watch(dayGraphProvider).value ?? DayGraph.empty;
    final day = ref.watch(selectedDayProvider);
    final entries = ref.watch(journalProvider).value ?? const <JournalEntry>[];
    final prompts = JournalPrompts.forDay(graph, day);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: RoundIconButton(icon: Icons.arrow_back_rounded, color: Colors.transparent, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
        title: Text('JOURNAL', style: AppText.display(20)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 40 + bottom),
        children: [
          Text('Your words are stored as self-reported evidence. They can settle a conflict or confirm an inference.', style: AppText.body(13.5, color: AppColors.body)),
          const SectionHeader('Prompts'),
          for (final p in prompts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: _prompt?.id == p.id ? AppColors.ink : AppColors.white,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => setState(() => _prompt = _prompt?.id == p.id ? null : p),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(p.text, style: AppText.body(14, weight: FontWeight.w600, color: _prompt?.id == p.id ? AppColors.white : AppColors.ink)),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          AppTextField(controller: _c, hint: _prompt?.text ?? 'Write anything…', maxLines: 6, minLines: 3, fill: AppColors.white),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in _moods)
              ChoiceChip(
                label: Text(m.$2, style: AppText.body(12.5, weight: FontWeight.w700, color: _mood == m.$1 ? AppColors.white : AppColors.body)),
                selected: _mood == m.$1,
                selectedColor: AppColors.ink,
                backgroundColor: AppColors.white,
                showCheckmark: false,
                side: BorderSide.none,
                onSelected: (v) => setState(() => _mood = v ? m.$1 : null),
              ),
          ]),
          const SizedBox(height: 14),
          PillButton(label: 'Save entry', busy: _saving, onTap: () => _save(graph)),
          if (entries.isNotEmpty) const SectionHeader('Earlier'),
          for (final e in entries.take(30)) _entry(e, graph),
        ],
      ),
    );
  }

  Widget _entry(JournalEntry e, DayGraph g) {
    final d = TimeUtils.toDate(e.t);
    final ev = e.eventId == null ? null : g.eventById(e.eventId!);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('${TimeUtils.shortDay(d)} · ${TimeUtils.hhmm(e.t)}', style: AppText.mono(12)),
            const SizedBox(width: 8),
            const ProvenanceChip(Provenance.selfReported, compact: true),
            if (e.mood != null) ...[const SizedBox(width: 6), Text(e.mood!, style: AppText.body(11.5, color: AppColors.mute, weight: FontWeight.w600))],
            const Spacer(),
            RoundIconButton(
              icon: Icons.delete_outline_rounded,
              size: 34,
              color: Colors.transparent,
              iconColor: AppColors.mute,
              tooltip: 'Delete entry',
              onTap: () async {
                await ref.read(companionRepositoryProvider).deleteJournal(e.id);
                ref.read(dataVersionProvider.notifier).bump();
              },
            ),
          ]),
          const SizedBox(height: 8),
          Padding(padding: const EdgeInsets.only(right: 10), child: Text(e.text, style: AppText.body(14.5, height: 1.45))),
          if (ev != null)
            GestureDetector(
              onTap: () => Nav.openEvent(context, ev.id),
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('About: ${ev.label}', style: AppText.body(12.5, color: AppColors.blue, weight: FontWeight.w700)),
              ),
            ),
        ],
      ),
    );
  }
}
