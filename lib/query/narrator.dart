import '../core/models/enums.dart';
import '../core/models/timeline.dart';
import '../core/utils/time_utils.dart';
import 'ledger_validator.dart';

class Narration {
  const Narration({
    required this.text,
    required this.citedIds,
    required this.mode,
    required this.validation,
    this.rejectedCount = 0,
  });

  final String text;
  final List<String> citedIds;

  /// `local` (deterministic template) or `cloud` (LLM phrasing, ledger-validated).
  final String mode;

  /// passed | filtered | fallback | template
  final String validation;
  final int rejectedCount;
}

/// Deterministic, fully cited narration. Used on-device and as the fallback when the cloud fails.
abstract final class TemplateNarrator {
  static String statusKey(Provenance p) => switch (p) {
        Provenance.observed => 'observed',
        Provenance.inferred => 'inferred',
        Provenance.selfReported => 'self_reported',
        Provenance.contested => 'contested',
        Provenance.planned => 'planned',
      };

  static Map<String, String> statusMap(AssembledWindow w) => {
        for (final n in w.nodes) n.id: n.provenance == Provenance.inferred ? 'inferred' : statusKey(n.provenance),
      };

  static Narration compose(AssembledWindow w) {
    final sentences = <String>[];
    final cited = <String>{};
    for (final n in w.nodes) {
      final t = TimeUtils.hhmm(n.tEpoch);
      final prefix = n.citationPrefix;
      cited.add(n.id);
      final evidence = [
        for (final e in n.evidenceIds)
          if (e != n.id) e,
      ];
      final evCite = (evidence.isNotEmpty && prefix == 'E') ? '[S:${evidence.first}]' : '';
      if (evCite.isNotEmpty) cited.add(evidence.first);
      if (prefix == 'I' || n.provenance == Provenance.inferred) {
        sentences.add('At $t, inferred: ${n.label} [I:${n.id}].');
      } else if (n.provenance == Provenance.contested) {
        final note = n.conflict != null ? 'the evidence conflicts (${n.conflict})' : 'the evidence conflicts';
        sentences.add('At $t, ${n.label} [$prefix:${n.id}]$evCite, though $note.');
      } else if (n.provenance == Provenance.planned) {
        sentences.add("'${n.label}' was planned for $t [$prefix:${n.id}], but nothing confirms it happened.");
      } else {
        sentences.add('At $t, ${n.label} [$prefix:${n.id}]$evCite.');
      }
    }
    if (sentences.isEmpty) {
      return const Narration(text: LedgerValidator.noEvidence, citedIds: [], mode: 'local', validation: 'template');
    }
    return Narration(text: sentences.join(' '), citedIds: cited.toList()..sort(), mode: 'local', validation: 'template');
  }

  /// Grounded nodes in the wire format of `POST /api/v1/query/narrate`.
  static List<Map<String, Object?>> groundedNodes(AssembledWindow w) => [
        for (final n in w.nodes)
          {
            'id': n.id,
            'label': n.label,
            'time': TimeUtils.hhmm(n.tEpoch),
            'status': statusKey(n.provenance),
            'conf': double.parse(n.confidence.clamp(0.0, 1.0).toStringAsFixed(3)),
            'kind': switch (n.kind) {
              NodeKind.event => 'event',
              NodeKind.signal => 'signal',
              NodeKind.inference => 'inference',
            },
            if (n.rule != null) 'rule': n.rule,
            if (n.conflict != null) 'conflict': n.conflict,
            'evidence': n.evidenceIds,
            'premises': n.premises,
          },
      ];
}
