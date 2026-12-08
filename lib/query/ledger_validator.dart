/// The Ledger Invariant validator.
///
/// A language model may phrase, summarise and explain, but it may never create a fact. Every
/// sentence that survives must cite grounded node ids; inferred and contested claims must be
/// qualified. Mirrors `backend/app/core/validator.py`.
class ValidationResult {
  const ValidationResult({required this.text, required this.clean, required this.rejected, required this.citedIds});
  final String text;
  final bool clean;
  final List<String> rejected;
  final List<String> citedIds;
}

abstract final class LedgerValidator {
  static const String noEvidence = "I don't have enough verified evidence to answer that.";
  static final RegExp _citation = RegExp(r'\[(E|S|I):([A-Za-z0-9_\-]+)\]');
  static final RegExp _sentenceSplit = RegExp(r'(?<=[.!?])\s+');
  static const List<String> _qualifiers = ['likely', 'probably', 'inferred', 'possibly', 'may have', 'appears to'];
  static const List<String> _uncertainty = ['conflict', 'contested', 'uncertain', 'disagree', 'unclear', 'not sure', 'though', 'however'];
  static const List<String> _filler = ['hello', 'sure', 'here is', "here's"];

  static List<String> splitSentences(String text) =>
      [for (final s in text.trim().split(_sentenceSplit)) if (s.trim().isNotEmpty) s.trim()];

  static List<String> citedIds(String text) {
    final seen = <String>[];
    for (final m in _citation.allMatches(text)) {
      final id = m.group(2)!;
      if (!seen.contains(id)) seen.add(id);
    }
    return seen;
  }

  static bool checkSentence(String sentence, Set<String> validIds, Map<String, String> nodeStatus) {
    final s = sentence.trim();
    if (s == noEvidence) return true;
    final cites = _citation.allMatches(s).map((m) => m.group(2)!).toList();
    if (cites.isEmpty) {
      return s.length < 25 && _filler.any((w) => s.toLowerCase().contains(w));
    }
    if (cites.any((id) => !validIds.contains(id))) return false;
    final low = s.toLowerCase();
    final statuses = {for (final id in cites) nodeStatus[id]};
    if (statuses.contains('inferred') && !_qualifiers.any(low.contains)) return false;
    if (statuses.contains('contested') && !_uncertainty.any(low.contains)) return false;
    return true;
  }

  static ValidationResult validateAndFilter(String narrative, Set<String> validIds, Map<String, String> nodeStatus) {
    final kept = <String>[];
    final rejected = <String>[];
    for (final s in splitSentences(narrative)) {
      (checkSentence(s, validIds, nodeStatus) ? kept : rejected).add(s);
    }
    final text = kept.join(' ');
    return ValidationResult(text: text, clean: rejected.isEmpty, rejected: rejected, citedIds: citedIds(text));
  }
}
