import '../../core/models/graph.dart';
import '../advisors/advisor.dart';

class AdvisorPerspective {
  const AdvisorPerspective({required this.advisor, required this.lines});
  final AdvisorId advisor;
  final List<AdvisorInsight> lines;
}

class BoardroomResult {
  const BoardroomResult({required this.query, required this.perspectives, required this.consensus, required this.tradeOff, required this.mode});
  final String query;
  final List<AdvisorPerspective> perspectives;
  final List<AdvisorInsight> consensus;
  final String tradeOff;

  /// `local` (deterministic) or `cloud` (LLM phrasing, ledger-validated).
  final String mode;
}

/// Local, deterministic boardroom: each lens contributes what the graph supports, and the board
/// names the main trade-off. The cloud boardroom (FastAPI) adds natural-language phrasing on top.
abstract final class Boardroom {
  static const Map<String, String> _tradeOffs = {
    'work|bodyEnergy': 'Output now against energy later.',
    'work|relationships': 'Finishing the work against time with the people involved.',
    'work|socialConfidence': 'More preparation against the comfort of speaking spontaneously.',
    'work|meaning': 'What the deadline asks for against what matters to you.',
    'relationships|bodyEnergy': 'Being present for others against protecting your own rest.',
    'meaning|bodyEnergy': 'What feels meaningful against what is sustainable.',
  };

  static String tradeOffFor(List<AdvisorId> ids) {
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final a = ids[i].name;
        final b = ids[j].name;
        final hit = _tradeOffs['$a|$b'] ?? _tradeOffs['$b|$a'];
        if (hit != null) return hit;
      }
    }
    return 'Different lenses weigh the same facts differently. Choose which one you want to lead.';
  }

  static BoardroomResult deliberate(String query, List<AdvisorId> advisors, DayGraph g, DateTime day) {
    final perspectives = [
      for (final a in advisors) AdvisorPerspective(advisor: a, lines: AdvisorEngine.briefing(a, g, day).take(2).toList()),
    ];
    final consensus = <AdvisorInsight>[];
    for (final p in perspectives) {
      if (p.lines.isNotEmpty) consensus.add(p.lines.first);
    }
    return BoardroomResult(
      query: query,
      perspectives: perspectives,
      consensus: consensus,
      tradeOff: tradeOffFor(advisors),
      mode: 'local',
    );
  }
}
