import 'dart:math' as math;

import '../core/constants/app_constants.dart';
import '../core/models/enums.dart';
import '../core/models/signal.dart';
import '../core/utils/geo_utils.dart';
import '../core/utils/hash_utils.dart';
import '../core/utils/math_utils.dart';
import '../core/utils/text_utils.dart';
import 'draft.dart';

/// Event clustering (architecture guide, section 8): stay points, anchors, calendar shells, affinity.
abstract final class Clusterer {
  static const List<(String, List<String>)> _kindKeywords = [
    (EventKind.presentation, ['presentation', 'keynote', 'talk', 'demo', 'pitch', 'viva']),
    (EventKind.meeting, ['meeting', 'sync', 'standup', 'call', 'interview']),
    (EventKind.classKind, ['class', 'lecture', 'lab', 'tutorial', 'seminar']),
    (EventKind.meal, ['lunch', 'dinner', 'breakfast', 'coffee']),
    (EventKind.workout, ['gym', 'workout', 'run', 'yoga', 'training']),
  ];
  static const Map<String, int> _kindOrder = {'visit': 0, 'arrival': 1, 'departure': 3};

  static String? kindFromTitle(String title) {
    final words = tokenize(title.toLowerCase()).toSet();
    for (final (kind, keys) in _kindKeywords) {
      for (final k in keys) {
        if (words.contains(k)) return kind;
      }
    }
    return null;
  }

  static Set<String> sigTokens(Signal s) {
    final ents = s.payload['entities'];
    final extra = ents is List ? ents.map((e) => e.toString()).join(' ') : '';
    return tokenize('${s.text} $extra').toSet();
  }

  static String? _placeName(Signal s) => s.payloadString('place_name');

  // ------------------------------------------------------------- stay points

  static List<Visit> detectVisits(List<Signal> sigs) {
    final visits = <Visit>[];
    for (final s in sigs) {
      if (s.source == Sources.location && s.kind == 'stay_point' && s.hasGeo) {
        visits.add(Visit(
          id: stableId('e', ['visit', s.id]),
          tStart: s.tStart,
          tEnd: math.max(s.tEnd, s.tStart),
          lat: s.lat!,
          lon: s.lon!,
          locSigmaM: s.locSigmaM ?? 25.0,
          sigmaT: s.tSigmaS,
          placeName: _placeName(s),
          signalIds: [s.id],
        ));
      }
    }
    final precomputed = [...visits];

    bool covered(Signal f) {
      for (final v in precomputed) {
        if (v.tStart - 60 <= f.tStart &&
            f.tStart <= v.tEnd + 60 &&
            haversineM(v.lat, v.lon, f.lat!, f.lon!) <= PipelineConstants.stayRadiusM + v.locSigmaM) {
          return true;
        }
      }
      return false;
    }

    final fixes = [
      for (final s in sigs)
        if (s.source == Sources.location && s.kind == 'gps_fix' && s.hasGeo && !covered(s)) s,
    ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));

    var i = 0;
    final n = fixes.length;
    while (i < n) {
      var j = i + 1;
      while (j < n &&
          haversineM(fixes[i].lat!, fixes[i].lon!, fixes[j].lat!, fixes[j].lon!) <= PipelineConstants.stayRadiusM) {
        j++;
      }
      final last = j - 1;
      if (last > i && fixes[last].tEnd - fixes[i].tStart >= PipelineConstants.stayMinS) {
        final grp = fixes.sublist(i, j);
        final lat = grp.fold<double>(0, (a, f) => a + f.lat!) / grp.length;
        final lon = grp.fold<double>(0, (a, f) => a + f.lon!) / grp.length;
        final sigsM = [for (final f in grp) f.locSigmaM ?? 50.0];
        final ids = [for (final f in grp) f.id]..sort();
        visits.add(Visit(
          id: stableId('e', ['visit', ...ids]),
          tStart: grp.first.tStart,
          tEnd: grp.last.tEnd,
          lat: lat,
          lon: lon,
          locSigmaM: math.max(10.0, sigsM.fold<double>(0, (a, b) => a + b) / sigsM.length),
          sigmaT: grp.map((f) => f.tSigmaS).reduce(math.max),
          placeName: grp.map(_placeName).firstWhere((p) => p != null, orElse: () => null),
          signalIds: [for (final f in grp) f.id],
        ));
        i = j;
      } else {
        i++;
      }
    }
    visits.sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    return visits;
  }

  // ------------------------------------------------------------------ events

  static bool _isAnchor(Signal s) {
    final dur = s.tEnd - s.tStart;
    if (s.kind == 'app_session') return dur >= PipelineConstants.minAppSessionS;
    if (s.kind == 'voice_note' || s.kind == 'transcript') return dur >= PipelineConstants.minAudioS;
    return s.kind == 'share';
  }

  static String _anchorKind(Signal s) {
    if (s.kind == 'app_session') return EventKind.workSession;
    if (s.kind == 'share') return EventKind.share;
    return EventKind.speech;
  }

  static String _anchorLabel(Signal s) {
    if (s.kind == 'app_session') {
      if (s.payload['category'] == 'presentation') return 'Opened presentation';
      final app = s.payloadString('app');
      return app != null ? 'Used $app' : 'Used an app';
    }
    if (s.kind == 'share') {
      final doc = s.payloadString('doc');
      return doc != null ? 'Shared $doc' : 'Shared a document';
    }
    return 'Voice note';
  }

  static String _genericPlace(Visit v) => 'Place near ${v.lat.toStringAsFixed(3)}, ${v.lon.toStringAsFixed(3)}';

  static Visit? _parentOf(int t0, int t1, List<Visit> visits) {
    Visit? best;
    (double, int)? bestKey;
    for (final v in visits) {
      final gap = intervalGap(t0, t1, v.tStart, v.tEnd);
      if (gap > PipelineConstants.parentSlackS) continue;
      final key = (gap, -overlapSeconds(t0, t1, v.tStart, v.tEnd).toInt());
      if (bestKey == null || key.$1 < bestKey.$1 || (key.$1 == bestKey.$1 && key.$2 < bestKey.$2)) {
        best = v;
        bestKey = key;
      }
    }
    return best;
  }

  static double affinity(Signal s, EventDraft e) {
    final gap = intervalGap(s.tStart, s.tEnd, e.tStart, e.tEnd);
    final kTime = math.exp(-math.pow(gap / (PipelineConstants.tauS + s.tSigmaS), 2));
    var kGeo = 1.0;
    if (s.hasGeo && e.lat != null && e.lon != null) {
      final d = haversineM(s.lat!, s.lon!, e.lat!, e.lon!);
      final sigM = s.locSigmaM ?? 50.0;
      final kRaw = math.exp(-math.pow(d / (PipelineConstants.geoBaseM + sigM), 2));
      final trust = PipelineConstants.geoTrust['${s.source}:${s.kind}'] ?? 1.0;
      kGeo = 1.0 - trust * (1.0 - kRaw);
    }
    final sim = (s.embedding != null && e.embedding != null) ? cosine(s.embedding!, e.embedding!) : 0.5;
    final overlap = entityOverlap(sigTokens(s), e.tokens);
    final appName = s.payloadString('app');
    final app = (s.source == Sources.usage && appName != null && appName == e.primaryApp) ? 1.0 : 0.0;
    return PipelineConstants.wTime * kTime +
        PipelineConstants.wGeo * kGeo +
        PipelineConstants.wModel * sim +
        PipelineConstants.wEntity * overlap +
        PipelineConstants.wApp * app;
  }

  static void _recomputeEmbedding(EventDraft e, Map<String, Signal> byId) {
    final vecs = <List<double>>[];
    for (final l in e.links) {
      if (l.role == LinkRole.anchor || l.role == LinkRole.context) {
        final s = byId[l.signalId];
        if (s != null && s.embedding != null) vecs.add(s.embedding!);
      }
    }
    e.embedding = meanEmbedding(vecs);
  }

  static ({List<EventDraft> events, List<String> unclustered}) buildEvents(List<Signal> sigs, List<Visit> visits) {
    final byId = {for (final s in sigs) s.id: s};
    final events = <EventDraft>[];

    // 1. Visits with their arrival / departure children.
    for (final v in visits) {
      final place = v.placeName;
      final visitEv = EventDraft(
        id: v.id,
        label: place != null ? 'At $place' : _genericPlace(v),
        kind: EventKind.visit,
        tStart: v.tStart,
        tEnd: v.tEnd,
        placeName: place,
        lat: v.lat,
        lon: v.lon,
        anchorIds: [...v.signalIds],
      );
      visitEv.links.addAll([for (final sid in v.signalIds) LinkDraft(sid, LinkRole.anchor, 1.0)]);
      Signal? depSupport;
      final ordered = [...sigs]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
      for (final f in ordered) {
        if (f.source == Sources.location && f.kind == 'gps_fix' && f.hasGeo && !v.signalIds.contains(f.id)) {
          if (haversineM(v.lat, v.lon, f.lat!, f.lon!) > PipelineConstants.stayRadiusM &&
              v.tEnd - 600 <= f.tStart &&
              f.tStart <= v.tEnd + 1800) {
            depSupport = f;
            break;
          }
        }
      }
      final arr = EventDraft(
        id: stableId('e', ['arrive', v.id]),
        label: place != null ? 'Arrived at $place' : 'Arrived',
        kind: EventKind.arrival,
        tStart: v.tStart,
        tEnd: v.tStart,
        parentId: v.id,
        placeName: place,
        lat: v.lat,
        lon: v.lon,
        anchorIds: [v.signalIds.first],
        links: [LinkDraft(v.signalIds.first, LinkRole.anchor, 1.0)],
      );
      final dep = EventDraft(
        id: stableId('e', ['depart', v.id]),
        label: place != null ? 'Left $place' : 'Left',
        kind: EventKind.departure,
        tStart: v.tEnd,
        tEnd: v.tEnd,
        parentId: v.id,
        placeName: place,
        lat: v.lat,
        lon: v.lon,
        anchorIds: [v.signalIds.last],
        links: [LinkDraft(v.signalIds.last, LinkRole.anchor, 1.0)],
      );
      if (depSupport != null) {
        visitEv.links.add(LinkDraft(depSupport.id, LinkRole.support, 1.0));
        dep.links.add(LinkDraft(depSupport.id, LinkRole.support, 1.0));
      }
      for (final ev in [visitEv, arr, dep]) {
        _recomputeEmbedding(ev, byId);
        events.add(ev);
      }
    }

    // 2. Activity events from anchors.
    final anchorSigs = [
      for (final s in sigs)
        if (_isAnchor(s)) s,
    ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    var acts = <EventDraft>[];
    for (final s in anchorSigs) {
      final parent = _parentOf(s.tStart, math.max(s.tEnd, s.tStart), visits);
      final e = EventDraft(
        id: stableId('e', ['act', s.id]),
        label: _anchorLabel(s),
        kind: _anchorKind(s),
        tStart: s.tStart,
        tEnd: math.max(s.tEnd, s.tStart),
        parentId: parent?.id,
        placeName: parent?.placeName,
        lat: parent?.lat,
        lon: parent?.lon,
        primaryApp: s.payloadString('app'),
        anchorIds: [s.id],
        links: [LinkDraft(s.id, LinkRole.anchor, 1.0)],
      );
      e.tokens = sigTokens(s);
      e.embedding = s.embedding;
      acts.add(e);
    }

    // merge adjacent events (same parent, short gap, similar embeddings)
    final merged = <EventDraft>[];
    for (final e in acts) {
      if (merged.isNotEmpty) {
        final p = merged.last;
        final gap = e.tStart - p.tEnd;
        if (gap < PipelineConstants.mergeGapS &&
            p.parentId == e.parentId &&
            p.embedding != null &&
            e.embedding != null &&
            cosine(p.embedding!, e.embedding!) >= PipelineConstants.mergeSim) {
          p.tEnd = math.max(p.tEnd, e.tEnd);
          p.anchorIds.addAll(e.anchorIds);
          p.links.addAll(e.links);
          p.tokens = {...p.tokens, ...e.tokens};
          final ids = [...p.anchorIds]..sort();
          p.id = stableId('e', ['act', ...ids]);
          _recomputeEmbedding(p, byId);
          continue;
        }
      }
      merged.add(e);
    }
    acts = merged;
    events.addAll(acts);

    // 3. Calendar shells: merge into an overlapping anchor event or keep as planned.
    final cals = [
      for (final s in sigs)
        if (s.source == Sources.calendar && s.kind == 'event_intent') s,
    ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    final planned = <EventDraft>[];
    for (final c in cals) {
      final title = c.payloadString('title');
      final dur = math.max(c.tEnd - c.tStart, 1);
      EventDraft? best;
      var bestFrac = 0.0;
      for (final e in acts) {
        if (e.calendarSignalId != null) continue;
        final frac = overlapSeconds(c.tStart, c.tEnd, e.tStart, e.tEnd) / dur;
        if (frac > bestFrac) {
          best = e;
          bestFrac = frac;
        }
      }
      final kind = title != null ? kindFromTitle(title) : null;
      if (best != null && bestFrac >= PipelineConstants.shellMatchOverlap) {
        best.links.add(LinkDraft(c.id, LinkRole.context, round3(bestFrac)));
        best.calendarSignalId = c.id;
        if (title != null) best.label = title;
        if (kind != null) best.kind = kind;
        best.tokens = {...best.tokens, ...sigTokens(c)};
        _recomputeEmbedding(best, byId);
      } else {
        final shell = EventDraft(
          id: stableId('e', ['plan', c.id]),
          label: title ?? 'Planned event',
          kind: kind ?? EventKind.planned,
          tStart: c.tStart,
          tEnd: math.max(c.tEnd, c.tStart),
          status: EventStatus.planned,
          isPlanned: true,
          placeName: c.payloadString('location'),
          lat: c.lat,
          lon: c.lon,
          anchorIds: [c.id],
          calendarSignalId: c.id,
          links: [LinkDraft(c.id, LinkRole.anchor, 1.0)],
        );
        shell.tokens = sigTokens(c);
        shell.embedding = c.embedding;
        planned.add(shell);
      }
    }
    events.addAll(planned);

    // 4. Link remaining signals.
    final anchored = <String>{for (final e in events) ...e.anchorIds};
    final candidates = [...acts, ...planned];
    final linkable = [
      for (final s in sigs)
        if (s.source != Sources.location && s.source != Sources.user && s.source != Sources.calendar && !anchored.contains(s.id)) s,
    ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    final evById = {for (final e in events) e.id: e};
    final linkedTo = <String, String>{};
    final unclustered = <String>[];

    void attach(Signal s, EventDraft e, String role, double weight) {
      e.links.add(LinkDraft(s.id, role, round3(weight)));
      linkedTo[s.id] = e.id;
    }

    final deferred = <Signal>[];
    for (final s in linkable) {
      final direct = s.payload['event_id'];
      if (s.source == Sources.journal && direct is String && evById.containsKey(direct)) {
        attach(s, evById[direct]!, LinkRole.support, 1.0);
        continue;
      }
      if (s.payload['refers_to'] is String) {
        deferred.add(s);
        continue;
      }
      _assign(s, candidates, attach, unclustered);
    }
    for (final s in deferred) {
      final ref = s.payload['refers_to'];
      final targetId = ref is String ? linkedTo[ref] : null;
      if (targetId != null && evById.containsKey(targetId)) {
        attach(s, evById[targetId]!, LinkRole.weak, 0.3);
      } else {
        _assign(s, candidates, attach, unclustered);
      }
    }

    for (final e in planned) {
      if (e.links.any((l) => l.signalId != e.calendarSignalId)) {
        e.isPlanned = false;
        e.status = EventStatus.observed;
      }
    }
    for (final e in candidates) {
      _recomputeEmbedding(e, byId);
    }

    // 5. Parent assignment for planned shells that gained evidence, then order.
    for (final e in planned) {
      if (e.parentId == null && !e.isPlanned) {
        final p = _parentOf(e.tStart, e.tEnd, visits);
        if (p != null) e.parentId = p.id;
      }
    }
    events.sort((a, b) => cmpChain([
          a.tStart.compareTo(b.tStart),
          (_kindOrder[a.kind] ?? 2).compareTo(_kindOrder[b.kind] ?? 2),
          a.id.compareTo(b.id),
        ]));
    return (events: events, unclustered: unclustered);
  }

  static void _assign(
    Signal s,
    List<EventDraft> candidates,
    void Function(Signal, EventDraft, String, double) attach,
    List<String> unclustered,
  ) {
    EventDraft? best;
    var bestA = -1.0;
    final ordered = [...candidates]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    for (final e in ordered) {
      final a = affinity(s, e);
      if (a > bestA + 1e-12) {
        best = e;
        bestA = a;
      }
    }
    if (best != null && bestA >= PipelineConstants.affinityThreshold) {
      attach(s, best, bestA >= 0.6 ? LinkRole.support : LinkRole.context, bestA);
    } else {
      unclustered.add(s.id);
    }
  }
}
