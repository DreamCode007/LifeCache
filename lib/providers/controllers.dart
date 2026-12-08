import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../companion/advisors/advisor.dart';
import '../companion/boardroom/boardroom.dart';
import '../companion/sessions/session_engine.dart';
import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/models/timeline.dart';
import '../core/utils/time_utils.dart';
import '../data/fastapi_client.dart';
import '../pipeline/assembler.dart';
import '../query/hybrid_retriever.dart';
import '../query/ledger_validator.dart';
import '../query/narrator.dart';
import '../query/query_engine.dart';
import 'providers.dart';

// ======================================================================== Ask

class AskState {
  const AskState({this.question = '', this.loading = false, this.result, this.narration, this.error, this.history = const []});
  final String question;
  final bool loading;
  final AskResult? result;
  final Narration? narration;
  final String? error;
  final List<String> history;

  AskState copyWith({
    String? question,
    bool? loading,
    AskResult? result,
    Narration? narration,
    String? error,
    List<String>? history,
    bool clearResult = false,
  }) =>
      AskState(
        question: question ?? this.question,
        loading: loading ?? this.loading,
        result: clearResult ? null : (result ?? this.result),
        narration: clearResult ? null : (narration ?? this.narration),
        error: error,
        history: history ?? this.history,
      );
}

class AskNotifier extends Notifier<AskState> {
  @override
  AskState build() => const AskState();

  Future<void> ask(String question) async {
    final q = question.trim();
    if (q.isEmpty) return;
    state = state.copyWith(question: q, loading: true, clearResult: true, error: null);
    try {
      final graph = await ref.read(askGraphProvider.future);
      final engine = QueryEngine(graph);
      final result = engine.answer(q, DateTime.now());
      await _finish(result);
    } on Object {
      state = state.copyWith(loading: false, error: 'Something went wrong while looking that up.');
    }
  }

  /// The person tapped one of the candidate chips.
  Future<void> pick(String eventId) async {
    final prev = state.result;
    state = state.copyWith(loading: true, error: null);
    final graph = await ref.read(askGraphProvider.future);
    final focused = QueryEngine(graph).focus(state.question, eventId, time: prev?.time, keywords: prev?.keywords ?? const []);
    if (focused == null) {
      state = state.copyWith(loading: false, error: 'That event is no longer available.');
      return;
    }
    await _finish(focused);
  }

  Future<void> _finish(AskResult result) async {
    final window = result.window;
    Narration? narration;
    if (window != null && !window.isEmpty && result.mode != AskMode.ambiguous) {
      narration = TemplateNarrator.compose(window);
      final api = ref.read(apiClientProvider);
      if (api != null) {
        try {
          final cloud = await api.narrate(state.question, TemplateNarrator.groundedNodes(window));
          // Never trust the network: re-check the Ledger Invariant on this device too.
          final v = LedgerValidator.validateAndFilter(cloud.text, window.validIds, TemplateNarrator.statusMap(window));
          if (v.text.isNotEmpty) {
            narration = Narration(
              text: v.text,
              citedIds: v.citedIds,
              mode: cloud.mode,
              validation: v.clean ? cloud.validation : 'filtered',
              rejectedCount: cloud.rejectedCount + v.rejected.length,
            );
          }
        } on ApiException {
          // The local, deterministic narration already stands; the cloud only improves phrasing.
        }
      }
      await ref.read(companionRepositoryProvider).audit(
            'ask.narrate',
            state.question,
            [for (final n in window.nodes) if (n.kind == NodeKind.event) n.id],
          );
    }
    final hist = [state.question, ...state.history.where((h) => h != state.question)].take(8).toList();
    state = state.copyWith(loading: false, result: result, narration: narration, history: hist);
  }

  void clear() => state = AskState(history: state.history);
}

final askProvider = NotifierProvider<AskNotifier, AskState>(AskNotifier.new);

// ================================================================ Advisor chat

class ChatBubble {
  const ChatBubble({required this.fromUser, required this.text, this.citedIds = const [], this.notice = false});
  final bool fromUser;
  final String text;
  final List<String> citedIds;
  final bool notice;
}

class AdvisorChatState {
  const AdvisorChatState({this.advisor = AdvisorId.work, this.bubbles = const [], this.streaming = false, this.error, this.mode = 'local'});
  final AdvisorId advisor;
  final List<ChatBubble> bubbles;
  final bool streaming;
  final String? error;
  final String mode;

  AdvisorChatState copyWith({AdvisorId? advisor, List<ChatBubble>? bubbles, bool? streaming, String? error, String? mode}) =>
      AdvisorChatState(
        advisor: advisor ?? this.advisor,
        bubbles: bubbles ?? this.bubbles,
        streaming: streaming ?? this.streaming,
        error: error,
        mode: mode ?? this.mode,
      );
}

class AdvisorChatNotifier extends Notifier<AdvisorChatState> {
  @override
  AdvisorChatState build() => const AdvisorChatState();

  void open(AdvisorId a) {
    if (state.advisor == a && state.bubbles.isNotEmpty) return;
    state = AdvisorChatState(advisor: a, mode: ref.read(apiClientProvider) == null ? 'local' : 'cloud');
  }

  Future<void> send(String message) async {
    final text = message.trim();
    if (text.isEmpty || state.streaming) return;
    final bubbles = [...state.bubbles, ChatBubble(fromUser: true, text: text)];
    state = state.copyWith(bubbles: bubbles, streaming: true, error: null);
    final graph = await ref.read(recentGraphProvider.future);
    final day = ref.read(selectedDayProvider);
    final api = ref.read(apiClientProvider);
    final advisor = state.advisor;
    final dayWindow = Assembler.assembleWindow(
      graph,
      TimeUtils.toEpoch(day),
      TimeUtils.toEpoch(TimeUtils.nextDay(day)) - 1,
    );
    final audit = ref.read(companionRepositoryProvider);
    if (api == null) {
      final lines = AdvisorEngine.briefing(advisor, graph, day);
      final reply = <ChatBubble>[
        if (lines.isEmpty)
          const ChatBubble(fromUser: false, text: LedgerNoEvidence.text)
        else
          for (final l in lines) ChatBubble(fromUser: false, text: l.text, citedIds: l.citedIds),
        const ChatBubble(
          fromUser: false,
          notice: true,
          text: 'Local mode: this is what your evidence says. Turn on cloud mode in Privacy to talk it through.',
        ),
      ];
      await audit.audit('advisor.local.${advisor.wire}', text, [for (final b in reply) ...b.citedIds]);
      state = state.copyWith(bubbles: [...bubbles, ...reply], streaming: false, mode: 'local');
      return;
    }
    final history = [
      for (final b in bubbles.where((b) => !b.notice).take(bubbles.length - 1).toList().reversed.take(8).toList().reversed)
        {'role': b.fromUser ? 'user' : 'assistant', 'content': b.text},
    ];
    final acc = <ChatBubble>[];
    try {
      await for (final ev in api.advisorChat(
        advisorWireId: advisor.wire,
        message: text,
        nodes: TemplateNarrator.groundedNodes(dayWindow),
        facts: const [],
        history: history,
      )) {
        switch (ev.type) {
          case 'sentence':
            acc.add(ChatBubble(fromUser: false, text: ev.text, citedIds: LedgerCitations.ids(ev.text)));
          case 'notice':
            acc.add(ChatBubble(fromUser: false, text: ev.text, notice: true));
          case 'error':
            state = state.copyWith(error: ev.text);
          case 'done':
            state = state.copyWith(mode: ev.mode == 'llm' ? 'cloud' : 'local');
          default:
            break;
        }
        state = state.copyWith(bubbles: [...bubbles, ...acc]);
      }
      await audit.audit('advisor.cloud.${advisor.wire}', text, [for (final n in dayWindow.nodes) n.id]);
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
    } finally {
      state = state.copyWith(streaming: false);
    }
  }
}

final advisorChatProvider = NotifierProvider<AdvisorChatNotifier, AdvisorChatState>(AdvisorChatNotifier.new);

/// Small helpers shared by chat bubbles.
abstract final class LedgerNoEvidence {
  static const String text = "I don't have enough verified evidence to answer that.";
}

abstract final class LedgerCitations {
  static final RegExp _re = RegExp(r'\[(?:E|S|I):([A-Za-z0-9_\-]+)\]');

  static List<String> ids(String text) => [
        for (final m in _re.allMatches(text)) m.group(1)!,
      ];

  static String strip(String text) => text
      .replaceAll(_re, '')
      .replaceAllMapped(RegExp(r'\s+([.,!?])'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
}

// ================================================================== Boardroom

class BoardroomState {
  const BoardroomState({this.loading = false, this.local, this.cloud, this.error});
  final bool loading;
  final BoardroomResult? local;
  final BoardroomReply? cloud;
  final String? error;
}

class BoardroomNotifier extends Notifier<BoardroomState> {
  @override
  BoardroomState build() => const BoardroomState();

  Future<void> run(String query, List<AdvisorId> advisors) async {
    final q = query.trim();
    if (q.isEmpty || advisors.length < 2) return;
    state = const BoardroomState(loading: true);
    final graph = await ref.read(recentGraphProvider.future);
    final day = ref.read(selectedDayProvider);
    final local = Boardroom.deliberate(q, advisors, graph, day);
    final api = ref.read(apiClientProvider);
    BoardroomReply? cloud;
    String? error;
    final window = Assembler.assembleWindow(graph, TimeUtils.toEpoch(day), TimeUtils.toEpoch(TimeUtils.nextDay(day)) - 1);
    if (api != null) {
      try {
        cloud = await api.boardroom(
          query: q,
          advisors: [for (final a in advisors) a.wire],
          nodes: TemplateNarrator.groundedNodes(window),
          facts: const [],
        );
      } on ApiException catch (e) {
        error = e.message;
      }
    }
    await ref.read(companionRepositoryProvider).audit('boardroom', q, [for (final n in window.nodes) n.id]);
    state = BoardroomState(local: local, cloud: cloud, error: error);
  }

  void reset() => state = const BoardroomState();
}

final boardroomProvider = NotifierProvider<BoardroomNotifier, BoardroomState>(BoardroomNotifier.new);

// =================================================================== Sessions

class SessionLine {
  const SessionLine({required this.fromUser, required this.text});
  final bool fromUser;
  final String text;
}

class SessionUiState {
  const SessionUiState({
    this.type,
    this.turn = 0,
    this.lines = const [],
    this.session = const SessionState(),
    this.complete = false,
    this.busy = false,
    this.error,
    this.applied = 0,
  });

  final SessionType? type;
  final int turn;
  final List<SessionLine> lines;
  final SessionState session;
  final bool complete;
  final bool busy;
  final String? error;

  /// How many things this session changed so far.
  final int applied;

  SessionUiState copyWith({
    SessionType? type,
    int? turn,
    List<SessionLine>? lines,
    SessionState? session,
    bool? complete,
    bool? busy,
    String? error,
    int? applied,
  }) =>
      SessionUiState(
        type: type ?? this.type,
        turn: turn ?? this.turn,
        lines: lines ?? this.lines,
        session: session ?? this.session,
        complete: complete ?? this.complete,
        busy: busy ?? this.busy,
        error: error,
        applied: applied ?? this.applied,
      );
}

class SessionNotifier extends Notifier<SessionUiState> {
  @override
  SessionUiState build() => const SessionUiState();

  Future<SessionTurn> _run(SessionType type, int turn, String input, SessionState st, DayGraph graph) async {
    final api = ref.read(apiClientProvider);
    if (api != null) {
      try {
        return await api.sessionTurn(type, turn, input, st);
      } on ApiException {
        // Fall through to the identical on-device engine.
      }
    }
    return SessionEngine.run(type, turn, input, st, relevantFor: (decision) => _relevant(graph, decision));
  }

  List<EventRef> _relevant(DayGraph g, String decision) {
    final docs = <RetrievalDoc>[
      for (final e in g.events)
        RetrievalDoc(
          event: e,
          text: [
            for (final l in g.linksOf(e.id))
              if (l.role != LinkRole.weak && (g.signals[l.signalId]?.text.isNotEmpty ?? false)) g.signals[l.signalId]!.text,
          ].join(' '),
        ),
    ];
    final r = HybridRetriever(docs).search(decision, null);
    return [
      for (final s in r.ranked.take(4)) EventRef(id: s.event.id, label: s.event.label, time: TimeUtils.hhmm(s.event.tStart)),
    ];
  }

  Future<void> start(SessionType type) async {
    state = SessionUiState(type: type, busy: true);
    final graph = await ref.read(recentGraphProvider.future);
    final facts = (await ref.read(memoryFactsProvider.future)).where((f) => f.isProposed).toList();
    final day = ref.read(selectedDayProvider);
    final initial = SessionEngine.initialState(type, graph, facts, day);
    final turn = await _run(type, 0, '', initial, graph);
    state = SessionUiState(
      type: type,
      turn: 1,
      session: turn.state,
      lines: [SessionLine(fromUser: false, text: turn.prompt)],
      complete: turn.isComplete,
    );
  }

  Future<void> send(String input) async {
    final type = state.type;
    final text = input.trim();
    if (type == null || text.isEmpty || state.busy || state.complete) return;
    state = state.copyWith(busy: true, error: null, lines: [...state.lines, SessionLine(fromUser: true, text: text)]);
    try {
      final graph = await ref.read(recentGraphProvider.future);
      final turn = await _run(type, state.turn, text, state.session, graph);
      var applied = state.applied;
      if (!turn.mutations.isEmpty) {
        await ref.read(feedbackProvider).applySession(turn.mutations, graph);
        applied += 1;
        ref.read(dataVersionProvider.notifier).bump();
      }
      // Keep the engine's view of the world fresh after a change.
      state = state.copyWith(
        busy: false,
        turn: state.turn + 1,
        session: turn.state,
        complete: turn.isComplete,
        applied: applied,
        lines: [...state.lines, SessionLine(fromUser: false, text: turn.prompt)],
      );
    } on Object {
      state = state.copyWith(busy: false, error: 'That did not work. Please try again.');
    }
  }

  void reset() => state = const SessionUiState();
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionUiState>(SessionNotifier.new);
