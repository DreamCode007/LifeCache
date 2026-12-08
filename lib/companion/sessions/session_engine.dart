import '../../core/models/enums.dart';
import '../../core/models/graph.dart';
import '../../core/utils/text_utils.dart';
import '../../core/utils/time_utils.dart';

/// Guided sessions as a deterministic state machine (mirrors `backend/app/core/sessions.py`).
/// Mutations come from the person's own words by fixed rules, so no model ever creates a fact.
enum SessionType {
  morningPrep('morning_prep', 'Morning prep', 'Plan the day ahead'),
  eveningDebrief('evening_debrief', 'Evening debrief', 'Check the day, fix what is off'),
  decisionUnpack('decision_unpack', 'Decision unpack', 'Think a decision through');

  const SessionType(this.wire, this.title, this.subtitle);
  final String wire;
  final String title;
  final String subtitle;
}

class EventRef {
  const EventRef({required this.id, this.label = '', this.time});
  final String id;
  final String label;
  final String? time;

  Map<String, Object?> toJson() => {'id': id, 'label': label, if (time != null) 'time': time};
  factory EventRef.fromJson(Map<String, Object?> j) =>
      EventRef(id: j['id']! as String, label: (j['label'] as String?) ?? '', time: j['time'] as String?);
}

class OpenContradictionRef {
  const OpenContradictionRef({required this.id, required this.claimA, required this.claimB, this.eventId});
  final String id;
  final String claimA;
  final String claimB;
  final String? eventId;

  Map<String, Object?> toJson() => {'id': id, 'claim_a': claimA, 'claim_b': claimB, if (eventId != null) 'event_id': eventId};
  factory OpenContradictionRef.fromJson(Map<String, Object?> j) => OpenContradictionRef(
      id: j['id']! as String, claimA: j['claim_a']! as String, claimB: j['claim_b']! as String, eventId: j['event_id'] as String?);
}

class InferenceRef {
  const InferenceRef({required this.id, required this.statement});
  final String id;
  final String statement;
  Map<String, Object?> toJson() => {'id': id, 'statement': statement};
  factory InferenceRef.fromJson(Map<String, Object?> j) => InferenceRef(id: j['id']! as String, statement: j['statement']! as String);
}

class FactRef {
  const FactRef({required this.id, required this.text});
  final String id;
  final String text;
  Map<String, Object?> toJson() => {'id': id, 'text': text};
  factory FactRef.fromJson(Map<String, Object?> j) => FactRef(id: j['id']! as String, text: j['text']! as String);
}

class SessionState {
  const SessionState({
    this.unconfirmedEvents = const [],
    this.openContradictions = const [],
    this.uncertainInferences = const [],
    this.proposedFacts = const [],
    this.todayEvents = const [],
    this.relevantEvents = const [],
    this.handled = const [],
    this.notes = const {},
    this.maxItems = 3,
  });

  final List<EventRef> unconfirmedEvents;
  final List<OpenContradictionRef> openContradictions;
  final List<InferenceRef> uncertainInferences;
  final List<FactRef> proposedFacts;
  final List<EventRef> todayEvents;
  final List<EventRef> relevantEvents;
  final List<String> handled;
  final Map<String, String> notes;
  final int maxItems;

  SessionState copyWith({List<EventRef>? relevantEvents, List<String>? handled, Map<String, String>? notes}) => SessionState(
        unconfirmedEvents: unconfirmedEvents,
        openContradictions: openContradictions,
        uncertainInferences: uncertainInferences,
        proposedFacts: proposedFacts,
        todayEvents: todayEvents,
        relevantEvents: relevantEvents ?? this.relevantEvents,
        handled: handled ?? this.handled,
        notes: notes ?? this.notes,
        maxItems: maxItems,
      );

  Map<String, Object?> toJson() => {
        'unconfirmed_events': [for (final e in unconfirmedEvents) e.toJson()],
        'open_contradictions': [for (final c in openContradictions) c.toJson()],
        'uncertain_inferences': [for (final i in uncertainInferences) i.toJson()],
        'proposed_facts': [for (final f in proposedFacts) f.toJson()],
        'today_events': [for (final e in todayEvents) e.toJson()],
        'relevant_events': [for (final e in relevantEvents) e.toJson()],
        'handled': handled,
        'notes': notes,
        'max_items': maxItems,
      };

  factory SessionState.fromJson(Map<String, Object?> j) {
    List<T> list<T>(String k, T Function(Map<String, Object?>) f) =>
        [for (final e in (j[k] as List? ?? const [])) f(Map<String, Object?>.from(e as Map))];
    return SessionState(
      unconfirmedEvents: list('unconfirmed_events', EventRef.fromJson),
      openContradictions: list('open_contradictions', OpenContradictionRef.fromJson),
      uncertainInferences: list('uncertain_inferences', InferenceRef.fromJson),
      proposedFacts: list('proposed_facts', FactRef.fromJson),
      todayEvents: list('today_events', EventRef.fromJson),
      relevantEvents: list('relevant_events', EventRef.fromJson),
      handled: [for (final h in (j['handled'] as List? ?? const [])) h.toString()],
      notes: {for (final e in (j['notes'] as Map? ?? const {}).entries) e.key.toString(): e.value.toString()},
      maxItems: (j['max_items'] as num?)?.toInt() ?? 3,
    );
  }
}

class SessionMutations {
  SessionMutations();

  final List<String> confirmEvents = [];
  final List<String> rejectEvents = [];
  final List<String> confirmInferences = [];
  final List<String> rejectInferences = [];
  final List<({String id, String resolution})> resolveContradictions = [];
  final List<String> confirmFacts = [];
  final List<String> dismissFacts = [];
  final List<String> followUps = [];
  String? journalEntry;

  bool get isEmpty =>
      confirmEvents.isEmpty &&
      rejectEvents.isEmpty &&
      confirmInferences.isEmpty &&
      rejectInferences.isEmpty &&
      resolveContradictions.isEmpty &&
      confirmFacts.isEmpty &&
      dismissFacts.isEmpty &&
      followUps.isEmpty &&
      journalEntry == null;

  factory SessionMutations.fromJson(Map<String, Object?> j) {
    final m = SessionMutations();
    List<String> strs(String k) => [for (final e in (j[k] as List? ?? const [])) e.toString()];
    m.confirmEvents.addAll(strs('confirm_events'));
    m.rejectEvents.addAll(strs('reject_events'));
    m.confirmInferences.addAll(strs('confirm_inferences'));
    m.rejectInferences.addAll(strs('reject_inferences'));
    m.confirmFacts.addAll(strs('confirm_facts'));
    m.dismissFacts.addAll(strs('dismiss_facts'));
    m.followUps.addAll(strs('follow_ups'));
    for (final r in (j['resolve_contradictions'] as List? ?? const [])) {
      final map = r as Map;
      m.resolveContradictions.add((id: map['id'].toString(), resolution: map['resolution'].toString()));
    }
    m.journalEntry = j['journal_entry'] as String?;
    return m;
  }
}

class SessionTurn {
  const SessionTurn({required this.prompt, required this.isComplete, required this.mutations, required this.state});
  final String prompt;
  final bool isComplete;
  final SessionMutations mutations;
  final SessionState state;
}

class _Item {
  const _Item(this.kind, this.id, this.prompt);
  final String kind; // contradiction | inference | event | fact
  final String id;
  final String prompt;
}

abstract final class SessionEngine {
  static const List<String> _yes = ['yes', 'yeah', 'yep', 'yup', 'correct', 'right', 'true', 'confirm', 'confirmed', 'sure', 'ok', 'okay', 'definitely'];
  static const List<String> _no = ['no', 'nope', 'nah', 'wrong', 'incorrect', 'false', 'not', 'never', 'reject', 'dismiss', 'didnt', 'wasnt'];
  static const List<String> _unsure = ['not sure', 'unsure', "don't know", 'dont know', 'no idea', 'maybe', "can't remember", 'cant remember'];
  static const List<String> reflections = [
    'What is one thing from today you want to carry into tomorrow?',
    'What felt easier than you expected today?',
    'What would you do differently next time?',
  ];

  static bool? interpretYesNo(String text) {
    final low = text.toLowerCase().replaceAll('\u2019', "'");
    if (_unsure.any(low.contains)) return null;
    final words = {for (final m in RegExp(r"[a-z']+").allMatches(low.replaceAll("'", ''))) m.group(0)!};
    final yes = words.any(_yes.contains);
    final no = words.any(_no.contains);
    if (yes && !no) return true;
    if (no && !yes) return false;
    return null;
  }

  static String? interpretChoice(String text, String claimA, String claimB) {
    final user = tokenize(text).toSet();
    final a = tokenize(claimA).toSet();
    final b = tokenize(claimB).toSet();
    final sa = user.intersection(a.difference(b)).length;
    final sb = user.intersection(b.difference(a)).length;
    if (sa > sb) return 'prefer_a';
    if (sb > sa) return 'prefer_b';
    final words = {for (final m in RegExp(r'[a-z]+').allMatches(text.toLowerCase())) m.group(0)!};
    final first = words.contains('first') || words.contains('former') || words.contains('a');
    final second = words.contains('second') || words.contains('latter') || words.contains('b');
    if (first && !second) return 'prefer_a';
    if (second && !first) return 'prefer_b';
    return null;
  }

  static List<_Item> _queue(SessionState st) {
    final handled = st.handled.toSet();
    final items = <_Item>[
      for (final c in st.openContradictions) _Item('contradiction', c.id, "Your evidence disagrees. Was it '${c.claimA}' or '${c.claimB}'?"),
      for (final i in st.uncertainInferences) _Item('inference', i.id, "I inferred: '${i.statement}'. Is that right? (yes or no)"),
      for (final e in st.unconfirmedEvents)
        _Item('event', e.id, "Did '${e.label.isEmpty ? e.id : e.label}'${e.time != null ? ' at ${e.time}' : ''} actually happen? (yes or no)"),
      for (final f in st.proposedFacts) _Item('fact', f.id, "Should I remember this about you: '${f.text}'? (yes or no)"),
    ];
    final budget = (st.maxItems - handled.length).clamp(0, st.maxItems);
    return items.where((i) => !handled.contains(i.id)).take(budget).toList();
  }

  static String _clean(String text, int limit) {
    final s = text.replaceAll(RegExp(r'\[(?:E|S|I):[^\]]*\]'), '').replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();
    return s.length > limit ? s.substring(0, limit) : s;
  }

  /// Build the starting state for a session from the current graph.
  static SessionState initialState(
    SessionType type,
    DayGraph g,
    List<MemoryFact> proposedFacts,
    DateTime now,
  ) {
    final day = TimeUtils.dayStart(now);
    bool onDay(LifeEvent e) => TimeUtils.sameDay(TimeUtils.toDate(e.tStart), day);
    String? t(LifeEvent e) => TimeUtils.hhmm(e.tStart);
    switch (type) {
      case SessionType.morningPrep:
        final today = [
          for (final e in g.events)
            if (onDay(e) && !EventKind.isStructural(e.kind) && e.status != EventStatus.userRejected) e,
        ]..sort((a, b) => a.tStart.compareTo(b.tStart));
        return SessionState(todayEvents: [for (final e in today) EventRef(id: e.id, label: e.label, time: t(e))]);
      case SessionType.eveningDebrief:
        final open = [
          for (final c in g.contradictions)
            if (c.isOpen) c,
        ];
        final infs = [
          for (final i in g.inferences)
            if (i.status == 'inferred') i,
        ];
        final uncertain = [
          for (final e in g.events)
            if (onDay(e) &&
                !EventKind.isStructural(e.kind) &&
                e.userState == null &&
                (e.status == EventStatus.observed || e.status == EventStatus.planned) &&
                e.confidence < 0.6)
              e,
        ]..sort((a, b) => a.confidence.compareTo(b.confidence));
        return SessionState(
          openContradictions: [for (final c in open) OpenContradictionRef(id: c.id, claimA: c.labelA, claimB: c.labelB, eventId: c.eventId)],
          uncertainInferences: [for (final i in infs) InferenceRef(id: i.id, statement: i.statement)],
          unconfirmedEvents: [for (final e in uncertain) EventRef(id: e.id, label: e.label, time: t(e))],
          proposedFacts: [for (final f in proposedFacts) FactRef(id: f.id, text: '${f.predicate.replaceAll('_', ' ')}: ${f.object}')],
        );
      case SessionType.decisionUnpack:
        return const SessionState();
    }
  }

  static SessionTurn run(
    SessionType type,
    int turnIndex,
    String userInput,
    SessionState state, {
    List<EventRef> Function(String decision)? relevantFor,
  }) =>
      switch (type) {
        SessionType.eveningDebrief => _evening(turnIndex, userInput, state),
        SessionType.morningPrep => _morning(turnIndex, userInput, state),
        SessionType.decisionUnpack => _decision(turnIndex, userInput, state, relevantFor),
      };

  static SessionTurn _evening(int turnIndex, String userInput, SessionState st0) {
    var st = st0;
    final mut = SessionMutations();
    final text = userInput.trim();
    var queue = _queue(st);
    if (turnIndex == 0 || text.isEmpty) {
      if (queue.isEmpty) {
        return SessionTurn(
          prompt: 'Your day looks clear, nothing needs checking. ${reflections[turnIndex % reflections.length]}',
          isComplete: false, mutations: mut, state: st,
        );
      }
      final n = queue.length;
      return SessionTurn(
        prompt: "Let's close out your day. $n thing${n != 1 ? 's' : ''} to check. ${queue.first.prompt}",
        isComplete: false, mutations: mut, state: st,
      );
    }
    if (queue.isEmpty) {
      mut.journalEntry = _clean(text, 1000);
      return SessionTurn(
        prompt: "Thanks. I can save that to your journal as self-reported. That's the day done.",
        isComplete: true, mutations: mut, state: st,
      );
    }
    final cur = queue.first;
    var answered = false;
    if (cur.kind == 'contradiction') {
      final c = st.openContradictions.firstWhere((c) => c.id == cur.id);
      final choice = interpretChoice(text, c.claimA, c.claimB);
      if (choice != null) {
        mut.resolveContradictions.add((id: cur.id, resolution: choice));
        answered = true;
      }
    } else {
      final yn = interpretYesNo(text);
      if (yn != null) {
        answered = true;
        final target = switch (cur.kind) {
          'inference' => yn ? mut.confirmInferences : mut.rejectInferences,
          'event' => yn ? mut.confirmEvents : mut.rejectEvents,
          _ => yn ? mut.confirmFacts : mut.dismissFacts,
        };
        target.add(cur.id);
      }
    }
    if (!answered) {
      return SessionTurn(
        prompt: "I couldn't tell which you meant, so nothing changed. ${cur.prompt}",
        isComplete: false, mutations: mut, state: st,
      );
    }
    st = st.copyWith(handled: [...st.handled, cur.id]);
    queue = _queue(st);
    if (queue.isNotEmpty) {
      return SessionTurn(prompt: 'Thanks, updated. ${queue.first.prompt}', isComplete: false, mutations: mut, state: st);
    }
    return SessionTurn(
      prompt: 'Thanks, that settles it. ${reflections[turnIndex % reflections.length]}',
      isComplete: false, mutations: mut, state: st,
    );
  }

  static SessionTurn _morning(int turnIndex, String userInput, SessionState st) {
    final mut = SessionMutations();
    final text = userInput.trim();
    if (turnIndex == 0 || text.isEmpty) {
      final events = st.todayEvents.take(5).toList();
      final body = events.isNotEmpty
          ? 'Good morning. Today you have: ${events.map((e) => '${e.time != null ? '${e.time} ' : ''}${e.label.isEmpty ? e.id : e.label}').join('; ')}. '
          : 'Good morning. Your calendar looks open today. ';
      return SessionTurn(prompt: '${body}What do you most want to get out of today?', isComplete: false, mutations: mut, state: st);
    }
    mut.followUps.add("Today's intent: ${_clean(text, 200)}");
    return SessionTurn(
      prompt: "Got it. I'll keep that as your intent for today and check in this evening.",
      isComplete: true, mutations: mut, state: st,
    );
  }

  static SessionTurn _decision(int turnIndex, String userInput, SessionState st0, List<EventRef> Function(String)? relevantFor) {
    var st = st0;
    final mut = SessionMutations();
    final text = userInput.trim();
    if (turnIndex == 0 || (text.isEmpty && !st.notes.containsKey('decision'))) {
      return SessionTurn(prompt: 'What decision are you weighing?', isComplete: false, mutations: mut, state: st);
    }
    if (!st.notes.containsKey('decision')) {
      final decision = _clean(text, 300);
      final rel = (relevantFor?.call(decision) ?? st.relevantEvents).take(4).toList();
      st = st.copyWith(notes: {...st.notes, 'decision': decision}, relevantEvents: rel);
      final body = rel.isNotEmpty
          ? 'Here is what your history shows that may matter: ${rel.map((e) => '${e.time != null ? '${e.time} ' : ''}${e.label.isEmpty ? e.id : e.label}').join('; ')}. '
          : "I don't have past events that clearly relate to this. ";
      return SessionTurn(prompt: '${body}What matters most to you in this decision?', isComplete: false, mutations: mut, state: st);
    }
    final priority = _clean(text, 300);
    st = st.copyWith(notes: {...st.notes, 'priority': priority});
    mut.journalEntry = 'Decision: ${st.notes['decision']}. What matters most: $priority.';
    return SessionTurn(
      prompt: "You're weighing '${st.notes['decision']}' and you care most about '$priority'. "
          'A good next step is to write down one option that protects that priority. I can save this to your journal.',
      isComplete: true, mutations: mut, state: st,
    );
  }
}
