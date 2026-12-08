import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import 'normalizer.dart';
import 'source_adapter.dart';

/// Planned events. A calendar entry is intent: it never becomes an observed event by itself.
class CalendarAdapter extends SourceAdapter {
  CalendarAdapter(super.bridge);

  @override
  String get source => Sources.calendar;

  @override
  Future<List<Signal>> collect(int sinceMs, int untilMs) async {
    final out = <Signal>[];
    for (final r in await bridge.list('getCalendarEvents', sinceMs, untilMs)) {
      final id = strOf(r['id']);
      final s = intOf(r['startMs']);
      final e = intOf(r['endMs']);
      final title = strOf(r['title']);
      if (id == null || s == null || e == null || title == null) continue;
      final lat = numOf(r['lat']);
      final lon = numOf(r['lon']);
      final location = strOf(r['location']);
      final hasGeo = lat != null && lon != null;
      out.add(Normalizer.build(
        source: Sources.calendar,
        kind: 'event_intent',
        tStartMs: s,
        tEndMs: e,
        sigmaS: 60,
        key: id,
        lat: hasGeo ? lat : null,
        lon: hasGeo ? lon : null,
        locSigmaM: hasGeo ? 40.0 : null,
        text: [title, if (location != null) location].join(' '),
        payload: {'title': title, if (location != null) 'location': location, 'attendee_count': intOf(r['attendeeCount'])},
      ));
    }
    return out;
  }
}
