import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/graph.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../providers/providers.dart';
import '../../navigation.dart';
import '../../widgets/app_controls.dart';

String _factText(MemoryFact f) {
  final p = f.predicate.replaceAll('_', ' ');
  return '${p[0].toUpperCase()}${p.substring(1)}: ${f.object}';
}

class MemoryScreen extends ConsumerWidget {
  const MemoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facts = ref.watch(memoryFactsProvider);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: RoundIconButton(icon: Icons.arrow_back_rounded, color: Colors.transparent, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
        title: Text('MEMORY', style: AppText.display(20)),
      ),
      body: facts.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.ink)),
        error: (e, _) => const EmptyState(title: 'Could not load memory', message: 'Please try again.', icon: Icons.error_outline_rounded),
        data: (list) {
          final proposed = [for (final f in list) if (f.isProposed) f];
          final confirmed = [for (final f in list) if (f.isConfirmed) f];
          if (list.isEmpty) {
            return const EmptyState(
              title: 'Nothing remembered yet',
              message: 'When a pattern repeats across several days, I will propose it here. Nothing is remembered until you confirm it.',
              icon: Icons.psychology_alt_rounded,
            );
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 40 + bottom),
            children: [
              Text('I only propose what repeats and has evidence. You confirm, edit or dismiss.', style: AppText.body(13.5, color: AppColors.body)),
              if (proposed.isNotEmpty) const SectionHeader('Proposed'),
              for (final f in proposed) _FactCard(fact: f, proposed: true),
              if (confirmed.isNotEmpty) const SectionHeader('Remembered'),
              for (final f in confirmed) _FactCard(fact: f, proposed: false),
            ],
          );
        },
      ),
    );
  }
}

class _FactCard extends ConsumerWidget {
  const _FactCard({required this.fact, required this.proposed});
  final MemoryFact fact;
  final bool proposed;

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final c = TextEditingController(text: fact.object);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.sheet,
        title: Text('Edit', style: AppText.display(20)),
        content: AppTextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v.trim().isNotEmpty) {
      await ref.read(companionRepositoryProvider).editFact(fact.id, v.trim());
      ref.invalidate(memoryFactsProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(companionRepositoryProvider);
    Future<void> set(int s) async {
      await repo.setFactState(fact.id, s);
      ref.invalidate(memoryFactsProvider);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_factText(fact), style: AppText.body(15, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          GestureDetector(
            onTap: fact.provenanceEventIds.isEmpty ? null : () => Nav.openEvent(context, fact.provenanceEventIds.first),
            child: Text(
              'Seen in ${fact.provenanceEventIds.length} events · ${(fact.confidence * 100).round()}% sure',
              style: AppText.body(12.5, color: AppColors.blue, weight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (proposed) PillButton(label: 'Remember', dense: true, color: AppColors.teal, onTap: () => set(1)),
            PillButton(label: 'Edit', dense: true, outlined: true, onTap: () => _edit(context, ref)),
            PillButton(label: proposed ? 'Dismiss' : 'Forget', dense: true, outlined: true, color: AppColors.danger, onTap: () => set(-1)),
          ]),
        ],
      ),
    );
  }
}
