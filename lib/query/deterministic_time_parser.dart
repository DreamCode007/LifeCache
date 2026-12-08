import '../core/utils/time_utils.dart';

/// A resolved time expression. Resolution is rule-based, never model-based.
class TimeResolution {
  const TimeResolution({required this.start, required this.end, required this.label, required this.matched});

  final int start; // epoch seconds, inclusive
  final int end; // epoch seconds, exclusive
  final String label;

  /// The words that were understood as time, so retrieval can ignore them.
  final List<String> matched;
}

abstract final class DeterministicTimeParser {
  static const Map<String, int> _weekdays = {
    'monday': 1, 'mon': 1, 'tuesday': 2, 'tue': 2, 'tues': 2, 'wednesday': 3, 'wed': 3, 'thursday': 4, 'thu': 4,
    'thur': 4, 'thurs': 4, 'friday': 5, 'fri': 5, 'saturday': 6, 'sat': 6, 'sunday': 7, 'sun': 7,
  };
  static const Map<String, int> _months = {
    'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3, 'april': 4, 'apr': 4, 'may': 5,
    'june': 6, 'jun': 6, 'july': 7, 'jul': 7, 'august': 8, 'aug': 8, 'september': 9, 'sep': 9, 'sept': 9,
    'october': 10, 'oct': 10, 'november': 11, 'nov': 11, 'december': 12, 'dec': 12,
  };
  static const Map<String, (int, int)> _parts = {
    'morning': (5, 12), 'afternoon': (12, 17), 'evening': (17, 22), 'night': (21, 29), 'tonight': (21, 29),
  };

  static const List<String> timeWords = [
    'today', 'yesterday', 'tomorrow', 'tonight', 'last', 'this', 'past', 'week', 'month', 'ago', 'between', 'and', 'at',
    'around', 'from', 'to', 'morning', 'afternoon', 'evening', 'night', 'day', 'days', 'am', 'pm', 'on', 'before',
    'earlier', 'weeks', 'months',
  ];

  static final RegExp _iso = RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b');
  static final RegExp _dmySlash = RegExp(r'\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b');
  static final RegExp _dayMonth = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?([a-z]{3,9})(?:\s+(\d{4}))?\b');
  static final RegExp _monthDay = RegExp(r'\b([a-z]{3,9})\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?\b');
  static final RegExp _between = RegExp(
      r'\b(?:between|from)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s+(?:and|to|-)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b');
  static final RegExp _atTime = RegExp(r'\b(?:at|around|@)\s*(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b');
  static final RegExp _bareTime = RegExp(r'\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b');
  static final RegExp _daysAgo = RegExp(r'\b(\d{1,2}|a|one|two|three|four|five|six|seven)\s+(day|days|week|weeks)\s+ago\b');
  static const Map<String, int> _numWords = {'a': 1, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7};

  static int _hour(int h, String? mer) {
    if (mer == 'pm' && h < 12) return h + 12;
    if (mer == 'am' && h == 12) return 0;
    return h;
  }

  static DateTime? _safeDate(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, m, d);
    return dt.month == m ? dt : null;
  }

  /// Resolve [text] relative to [now]. Returns null when no time expression is present.
  static TimeResolution? parse(String text, DateTime now) {
    final low = text.toLowerCase().replaceAll(RegExp(r'[?!,;]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final today = TimeUtils.dayStart(now);
    final matched = <String>[];
    DateTime? dayStart;
    DateTime? dayEnd; // exclusive
    var label = '';

    void setDay(DateTime d, String l, List<String> words) {
      dayStart = d;
      dayEnd = TimeUtils.nextDay(d);
      label = l;
      matched.addAll(words);
    }

    // 1. Explicit dates.
    final iso = _iso.firstMatch(low);
    final dm = _dayMonth.firstMatch(low);
    final md = _monthDay.firstMatch(low);
    final slash = _dmySlash.firstMatch(low);
    if (iso != null) {
      final d = _safeDate(int.parse(iso.group(1)!), int.parse(iso.group(2)!), int.parse(iso.group(3)!));
      if (d != null) setDay(d, TimeUtils.shortDay(d), [iso.group(0)!]);
    }
    if (dayStart == null && dm != null && _months.containsKey(dm.group(2))) {
      final y = dm.group(3) != null ? int.parse(dm.group(3)!) : now.year;
      var d = _safeDate(y, _months[dm.group(2)]!, int.parse(dm.group(1)!));
      if (d != null && dm.group(3) == null && d.isAfter(today)) d = _safeDate(y - 1, d.month, d.day);
      if (d != null) setDay(d, TimeUtils.shortDay(d), [dm.group(0)!]);
    }
    if (dayStart == null && md != null && _months.containsKey(md.group(1))) {
      final y = md.group(3) != null ? int.parse(md.group(3)!) : now.year;
      var d = _safeDate(y, _months[md.group(1)!]!, int.parse(md.group(2)!));
      if (d != null && md.group(3) == null && d.isAfter(today)) d = _safeDate(y - 1, d.month, d.day);
      if (d != null) setDay(d, TimeUtils.shortDay(d), [md.group(0)!]);
    }
    if (dayStart == null && slash != null) {
      final a = int.parse(slash.group(1)!);
      final b = int.parse(slash.group(2)!);
      var y = slash.group(3) != null ? int.parse(slash.group(3)!) : now.year;
      if (y < 100) y += 2000;
      final d = _safeDate(y, b, a); // day/month
      if (d != null) setDay(d, TimeUtils.shortDay(d), [slash.group(0)!]);
    }

    // 2. Relative days and ranges.
    if (dayStart == null) {
      final ago = _daysAgo.firstMatch(low);
      if (ago != null) {
        final raw = ago.group(1)!;
        final n = int.tryParse(raw) ?? _numWords[raw] ?? 1;
        final unit = ago.group(2)!;
        final days = unit.startsWith('week') ? n * 7 : n;
        final d = DateTime(today.year, today.month, today.day - days);
        setDay(d, TimeUtils.shortDay(d), [ago.group(0)!]);
      }
    }
    if (dayStart == null) {
      if (low.contains('day before yesterday')) {
        setDay(DateTime(today.year, today.month, today.day - 2), 'Day before yesterday', ['day', 'before', 'yesterday']);
      } else if (RegExp(r'\byesterday\b').hasMatch(low)) {
        setDay(DateTime(today.year, today.month, today.day - 1), 'Yesterday', ['yesterday']);
      } else if (RegExp(r'\btomorrow\b').hasMatch(low)) {
        setDay(DateTime(today.year, today.month, today.day + 1), 'Tomorrow', ['tomorrow']);
      } else if (RegExp(r'\b(today|tonight)\b').hasMatch(low)) {
        setDay(today, 'Today', ['today']);
      }
    }
    if (dayStart == null) {
      final wk = RegExp(r'\b(last|this past|past|this|on)?\s*(monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thur|thu|friday|fri|saturday|sat|sunday|sun)\b')
          .firstMatch(low);
      if (wk != null && _weekdays.containsKey(wk.group(2))) {
        final target = _weekdays[wk.group(2)]!;
        var back = (today.weekday - target + 7) % 7;
        final q = wk.group(1);
        if (back == 0 && (q == 'last' || q == 'this past' || q == 'past')) back = 7;
        final d = DateTime(today.year, today.month, today.day - back);
        setDay(d, TimeUtils.shortDay(d), [wk.group(0)!.trim()]);
      }
    }
    if (dayStart == null) {
      final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
      if (RegExp(r'\blast week\b').hasMatch(low)) {
        dayStart = DateTime(monday.year, monday.month, monday.day - 7);
        dayEnd = monday;
        label = 'Last week';
        matched.addAll(['last', 'week']);
      } else if (RegExp(r'\bthis week\b').hasMatch(low)) {
        dayStart = monday;
        dayEnd = TimeUtils.nextDay(today);
        label = 'This week';
        matched.addAll(['this', 'week']);
      } else if (RegExp(r'\blast month\b').hasMatch(low)) {
        dayStart = DateTime(today.year, today.month - 1, 1);
        dayEnd = DateTime(today.year, today.month, 1);
        label = 'Last month';
        matched.addAll(['last', 'month']);
      } else if (RegExp(r'\bthis month\b').hasMatch(low)) {
        dayStart = DateTime(today.year, today.month, 1);
        dayEnd = TimeUtils.nextDay(today);
        label = 'This month';
        matched.addAll(['this', 'month']);
      }
    }

    // 3. Time of day.
    int? fromMin;
    int? toMin;
    final bt = _between.firstMatch(low);
    if (bt != null) {
      final m2 = bt.group(6) ?? bt.group(3);
      var m1 = bt.group(3) ?? bt.group(6);
      var h1 = int.parse(bt.group(1)!);
      final h2 = int.parse(bt.group(4)!);
      if (bt.group(3) == null && m2 == 'pm' && h1 > h2 && h1 < 12) m1 = 'am'; // "11 to 2 pm"
      h1 = _hour(h1, m1);
      final e = _hour(h2, m2);
      fromMin = h1 * 60 + (int.tryParse(bt.group(2) ?? '') ?? 0);
      toMin = e * 60 + (int.tryParse(bt.group(5) ?? '') ?? 0);
      if (toMin <= fromMin) toMin += 24 * 60;
      matched.add(bt.group(0)!);
      label = label.isEmpty ? '${_hm(fromMin)} to ${_hm(toMin)}' : '$label, ${_hm(fromMin)} to ${_hm(toMin)}';
    } else {
      final at = _atTime.firstMatch(low) ?? _bareTime.firstMatch(low);
      if (at != null) {
        final h = _hour(int.parse(at.group(1)!), at.group(3));
        final mi = int.tryParse(at.group(2) ?? '') ?? 0;
        if (h <= 24 && mi < 60) {
          fromMin = h * 60 + mi - 30;
          toMin = h * 60 + mi + 30;
          matched.add(at.group(0)!);
          label = label.isEmpty ? 'Around ${_hm(h * 60 + mi)}' : '$label, around ${_hm(h * 60 + mi)}';
        }
      } else {
        for (final e in _parts.entries) {
          if (RegExp('\\b${e.key}\\b').hasMatch(low)) {
            fromMin = e.value.$1 * 60;
            toMin = e.value.$2 * 60;
            matched.add(e.key);
            label = label.isEmpty ? e.key[0].toUpperCase() + e.key.substring(1) : (e.key == 'tonight' ? 'Tonight' : '$label ${e.key}');
            break;
          }
        }
      }
    }

    if (dayStart == null) {
      if (fromMin == null) return null;
      dayStart = today;
      dayEnd = TimeUtils.nextDay(today);
    }
    var s = dayStart!;
    var e = dayEnd!;
    if (fromMin != null && toMin != null) {
      final base = DateTime(s.year, s.month, s.day);
      s = base.add(Duration(minutes: fromMin));
      e = base.add(Duration(minutes: toMin));
    }
    return TimeResolution(start: TimeUtils.toEpoch(s), end: TimeUtils.toEpoch(e), label: label, matched: matched);
  }

  static String _hm(int minutes) {
    final m = minutes % (24 * 60);
    return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }
}
