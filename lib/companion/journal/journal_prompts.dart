import '../../core/models/enums.dart';
import '../../core/models/graph.dart';
import '../../core/utils/time_utils.dart';

class JournalPrompt {
  const JournalPrompt({required this.id, required this.text, this.eventId});
  final String id;
  final String text;
  final String? eventId;
}

/// Guided journal prompts: at most three, and one is tied to the most uncertain event of the day.
abstract final class JournalPrompts {
  static const List<String> _seeds = [
    'What went better today than you expected?',
    'What took more energy than it should have?',
    'Who made your day easier?',
    'What would you tell yourself at the start of this day?',
    'What are you proud of from today?',
  ];

  static List<JournalPrompt> forDay(DayGraph g, DateTime day) {
    final out = <JournalPrompt>[];
    final today = [
      for (final e in g.events)
        if (!EventKind.isStructural(e.kind) &&
            e.status != EventStatus.userRejected &&
            TimeUtils.sameDay(TimeUtils.toDate(e.tStart), day))
          e,
    ];
    LifeEvent? worst;
    for (final e in today) {
      final open = g.contradictionsOf(e.id).any((c) => c.isOpen);
      if (open || e.confidence < 0.6) {
        if (worst == null || (open && !g.contradictionsOf(worst.id).any((c) => c.isOpen)) || e.confidence < worst.confidence) worst = e;
      }
    }
    if (worst != null) {
      final open = g.contradictionsOf(worst.id).where((c) => c.isOpen).toList();
      out.add(JournalPrompt(
        id: 'p_uncertain_${worst.id}',
        eventId: worst.id,
        text: open.isNotEmpty
            ? 'Your records disagree about "${worst.label}". What actually happened?'
            : 'I am not sure about "${worst.label}". Can you tell me what it was?',
      ));
    }
    final seed = _seeds[day.weekday % _seeds.length];
    out.add(JournalPrompt(id: 'p_seed_${day.weekday}', text: seed));
    out.add(const JournalPrompt(id: 'p_tomorrow', text: 'What is one thing you want tomorrow to hold?'));
    return out.take(3).toList();
  }
}
