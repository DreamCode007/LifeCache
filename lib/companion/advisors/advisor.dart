import '../../core/models/enums.dart';
import '../../core/models/graph.dart';
import '../../core/utils/math_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../core/utils/time_utils.dart';

/// The five Kin lenses. Wire ids match the backend (`work`, `relationships`, ...).
enum AdvisorId {
  work('work', 'Work & Productivity', 'Work', 'Output, focus and deadlines',
      ['How did my preparation go?', 'What should I do before my next presentation?', 'Am I working at a good pace?']),
  relationships('relationships', 'Relationships', 'People', 'People and follow-ups',
      ['Who did I share things with this week?', 'Is there anyone I should follow up with?']),
  meaning('values', 'Values & Meaning', 'Values', 'Themes and what matters',
      ['What themes keep showing up for me?', 'What did I choose to confirm this week?']),
  bodyEnergy('body_energy', 'Body & Energy', 'Energy', 'Movement, rest and rhythm',
      ['How busy was my day?', 'Where did I get a break?']),
  socialConfidence('social_confidence', 'Social Confidence', 'Confidence', 'Speaking and social load',
      ['How did my last talk compare with earlier ones?', 'How can I feel steadier when presenting?']);

  const AdvisorId(this.wire, this.title, this.shortName, this.lens, this.starters);
  final String wire;
  final String title;
  final String shortName;
  final String lens;
  final List<String> starters;

  static AdvisorId? fromWire(String w) {
    for (final a in values) {
      if (a.wire == w) return a;
    }
    return null;
  }
}

class AdvisorInsight {
  const AdvisorInsight({required this.text, required this.citedIds, this.tone = 'info'});
  final String text;

  /// Event ids this statement stands on (shown as evidence chips).
  final List<String> citedIds;
  final String tone; // info | nudge | caution
}

abstract final class AdvisorRouter {
  static const Map<AdvisorId, List<String>> _keywords = {
    AdvisorId.work: ['work', 'deadline', 'presentation', 'project', 'meeting', 'slide', 'productiv', 'focus', 'prepar', 'assignment', 'exam', 'study'],
    AdvisorId.relationships: ['friend', 'family', 'partner', 'colleague', 'team', 'message', 'share', 'follow', 'relationship', 'teammate', 'mentor'],
    AdvisorId.meaning: ['meaning', 'matter', 'value', 'purpose', 'goal', 'important', 'why', 'theme', 'proud'],
    AdvisorId.bodyEnergy: ['tired', 'energy', 'sleep', 'rest', 'walk', 'exercise', 'stress', 'busy', 'break', 'burn', 'exhaust'],
    AdvisorId.socialConfidence: ['nervous', 'confiden', 'speak', 'audience', 'awkward', 'anxious', 'public', 'talk', 'filler'],
  };

  /// Best lens for a message; with [max] > 1 returns up to that many lenses that scored.
  static List<AdvisorId> route(String message, {int max = 1}) {
    final toks = tokenize(message);
    final scores = <AdvisorId, int>{};
    for (final a in AdvisorId.values) {
      var s = 0;
      for (final k in _keywords[a]!) {
        if (toks.any((t) => t.startsWith(k))) s++;
      }
      if (s > 0) scores[a] = s;
    }
    final ranked = scores.keys.toList()
      ..sort((a, b) => scores[b]! != scores[a]! ? scores[b]!.compareTo(scores[a]!) : a.index.compareTo(b.index));
    if (ranked.isEmpty) return [AdvisorId.work];
    return ranked.take(max).toList();
  }
}

/// Deterministic, evidence-cited briefings. They are what a lens says when no language model is
/// involved: every line is computed from the graph and names the events it stands on.
abstract final class AdvisorEngine {
  static bool _real(LifeEvent e) => !EventKind.isStructural(e.kind) && e.status != EventStatus.userRejected && e.status != EventStatus.planned;

  static List<LifeEvent> _onDay(DayGraph g, DateTime day) => [
        for (final e in g.events)
          if (_real(e) && TimeUtils.sameDay(TimeUtils.toDate(e.tStart), day)) e,
      ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));

  static bool _isTalk(LifeEvent e) => e.kind == EventKind.presentation || e.kind == EventKind.speech || e.kind == EventKind.meeting;

  static LifeEvent? _precedingSession(DayGraph g, LifeEvent talk) {
    LifeEvent? best;
    for (final e in g.events) {
      if (e.kind == EventKind.workSession && e.status != EventStatus.userRejected && e.tStart < talk.tStart && talk.tStart - e.tStart < 86400) {
        if (TimeUtils.sameDay(TimeUtils.toDate(e.tStart), TimeUtils.toDate(talk.tStart)) && (best == null || e.tStart < best.tStart)) best = e;
      }
    }
    return best;
  }

  /// (session, talk, lead seconds) for each talk that has a preparation session earlier that day.
  static List<(LifeEvent, LifeEvent, int)> prepPairs(DayGraph g) {
    final out = <(LifeEvent, LifeEvent, int)>[];
    final talks = [
      for (final e in g.events)
        if (e.kind == EventKind.presentation && e.status != EventStatus.userRejected) e,
    ]..sort((a, b) => a.tStart.compareTo(b.tStart));
    for (final t in talks) {
      final s = _precedingSession(g, t);
      if (s != null) out.add((s, t, t.tStart - s.tStart));
    }
    return out;
  }

  static double? _fillers(DayGraph g, LifeEvent e) {
    for (final l in g.linksOf(e.id)) {
      final v = g.signals[l.signalId]?.payload['fillers_per_min'];
      if (v is num) return v.toDouble();
    }
    return null;
  }

  static List<AdvisorInsight> briefing(AdvisorId id, DayGraph g, DateTime day) {
    final today = _onDay(g, day);
    final out = <AdvisorInsight>[];
    switch (id) {
      case AdvisorId.work:
        final pairs = prepPairs(g);
        final todays = [
          for (final p in pairs)
            if (TimeUtils.sameDay(TimeUtils.toDate(p.$2.tStart), day)) p,
        ];
        if (todays.isNotEmpty) {
          final p = todays.last;
          final earlier = [
            for (final q in pairs)
              if (q.$2.tStart < p.$2.tStart) q,
          ];
          var text = 'You opened your slides ${TimeUtils.duration(p.$3)} before "${p.$2.label}" began.';
          final cited = [p.$1.id, p.$2.id];
          var tone = 'info';
          if (earlier.length >= 2) {
            final avg = earlier.fold<int>(0, (a, q) => a + q.$3) ~/ earlier.length;
            text += ' Your last ${earlier.length} took about ${TimeUtils.duration(avg)} of lead time.';
            cited.addAll([for (final q in earlier.reversed.take(3)) q.$2.id]);
            if (p.$3 < avg ~/ 2) tone = 'nudge';
          }
          out.add(AdvisorInsight(text: text, citedIds: cited, tone: tone));
        }
        for (final e in today.where((e) => e.kind == EventKind.share)) {
          final talk = [
            for (final t in today)
              if (_isTalk(t) && t.tEnd <= e.tStart) t,
          ];
          if (talk.isNotEmpty) {
            final t = talk.last;
            out.add(AdvisorInsight(
              text: '"${e.label}" went out ${TimeUtils.duration(e.tStart - t.tEnd)} after "${t.label}" ended.',
              citedIds: [t.id, e.id],
            ));
          }
        }
        final contested = today.where((e) => e.status == EventStatus.contested).toList();
        if (contested.isNotEmpty) {
          out.add(AdvisorInsight(
            text: 'Your records disagree about "${contested.first.label}". Settling it keeps your timeline trustworthy.',
            citedIds: [contested.first.id],
            tone: 'caution',
          ));
        }
      case AdvisorId.relationships:
        for (final e in today.where((e) => e.kind == EventKind.share)) {
          String? target;
          for (final l in g.linksOf(e.id)) {
            final t = g.signals[l.signalId]?.payloadString('target');
            if (t != null) target = t;
          }
          out.add(AdvisorInsight(text: '${e.label}${target != null ? ' to $target' : ''}.', citedIds: [e.id]));
        }
        final msgs = <String>[];
        for (final e in today) {
          for (final l in g.linksOf(e.id)) {
            final s = g.signals[l.signalId];
            if (s != null && s.source == Sources.message) msgs.add(e.id);
          }
        }
        if (msgs.isNotEmpty) {
          out.add(AdvisorInsight(
            text: 'You sent ${msgs.length} message${msgs.length == 1 ? '' : 's'} around today\'s events.',
            citedIds: msgs.toSet().toList(),
          ));
        }
      case AdvisorId.meaning:
        final confirmed = [for (final e in today) if (e.status == EventStatus.userConfirmed) e];
        if (confirmed.isNotEmpty) {
          out.add(AdvisorInsight(
            text: 'You confirmed ${confirmed.length} thing${confirmed.length == 1 ? '' : 's'} yourself today. That is your voice in the record.',
            citedIds: [for (final e in confirmed) e.id],
          ));
        }
        final since = TimeUtils.toEpoch(day.subtract(const Duration(days: 30)));
        final counts = <String, List<String>>{};
        for (final e in g.events) {
          if (_real(e) && e.tStart >= since) {
            for (final t in tokenize(e.label).toSet()) {
              counts.putIfAbsent(t, () => []).add(e.id);
            }
          }
        }
        final top = counts.entries.where((e) => e.value.length >= 3 && e.key.length > 3).toList()
          ..sort((a, b) => cmpChain([b.value.length.compareTo(a.value.length), a.key.compareTo(b.key)]));
        if (top.isNotEmpty) {
          out.add(AdvisorInsight(
            text: '"${top.first.key}" shows up in ${top.first.value.length} of your events this month.',
            citedIds: top.first.value.take(4).toList(),
          ));
        }
      case AdvisorId.bodyEnergy:
        if (today.isNotEmpty) {
          final first = today.first;
          final last = today.last;
          out.add(AdvisorInsight(
            text: 'Your recorded activity ran from ${TimeUtils.hhmm(first.tStart)} to ${TimeUtils.hhmm(last.tEnd)} across ${today.length} event${today.length == 1 ? '' : 's'}.',
            citedIds: [first.id, last.id],
          ));
          LifeEvent? a;
          LifeEvent? b;
          var best = 0;
          for (var i = 0; i < today.length - 1; i++) {
            final gap = today[i + 1].tStart - today[i].tEnd;
            if (gap > best) {
              best = gap;
              a = today[i];
              b = today[i + 1];
            }
          }
          if (a != null && b != null && best >= 1800) {
            out.add(AdvisorInsight(
              text: 'Your longest quiet stretch was ${TimeUtils.duration(best)}, between "${a.label}" and "${b.label}".',
              citedIds: [a.id, b.id],
            ));
          }
        }
      case AdvisorId.socialConfidence:
        final talks = [
          for (final e in g.events)
            if (_isTalk(e) && e.status != EventStatus.userRejected && e.status != EventStatus.planned && _fillers(g, e) != null) e,
        ]..sort((a, b) => a.tStart.compareTo(b.tStart));
        final todays = [for (final t in talks) if (TimeUtils.sameDay(TimeUtils.toDate(t.tStart), day)) t];
        if (todays.isNotEmpty) {
          final t = todays.last;
          final f = _fillers(g, t)!;
          final earlier = [for (final q in talks) if (q.tStart < t.tStart) q];
          var text = '"${t.label}" ran ${TimeUtils.duration(t.tEnd - t.tStart)} with about ${f.toStringAsFixed(1)} filler words a minute.';
          final cited = [t.id];
          if (earlier.length >= 2) {
            final avg = earlier.fold<double>(0, (a, q) => a + _fillers(g, q)!) / earlier.length;
            text += ' Your last ${earlier.length} talks averaged ${avg.toStringAsFixed(1)}.';
            cited.addAll([for (final q in earlier.reversed.take(3)) q.id]);
          }
          out.add(AdvisorInsight(text: text, citedIds: cited));
        }
    }
    return out.take(3).toList();
  }
}
