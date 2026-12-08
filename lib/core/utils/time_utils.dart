/// Time helpers. When [tzOffsetMin] is null the device's local zone is used.
abstract final class TimeUtils {
  static DateTime toDate(int epochS) => DateTime.fromMillisecondsSinceEpoch(epochS * 1000);

  static int toEpoch(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

  static int nowEpoch() => toEpoch(DateTime.now());

  static String hhmm(int epochS, [int? tzOffsetMin]) {
    if (tzOffsetMin != null) {
      final s = (epochS + tzOffsetMin * 60) % 86400;
      return '${(s ~/ 3600).toString().padLeft(2, '0')}:${((s % 3600) ~/ 60).toString().padLeft(2, '0')}';
    }
    final d = toDate(epochS);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  static DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);

  static DateTime nextDay(DateTime d) => DateTime(d.year, d.month, d.day + 1);

  static const List<String> weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const List<String> months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static String weekdayName(DateTime d) => weekdays[d.weekday - 1];

  /// "Thu 19 Nov".
  static String shortDay(DateTime d) => '${weekdays[d.weekday - 1].substring(0, 3)} ${d.day} ${months[d.month - 1].substring(0, 3)}';

  /// "Thursday, 19 November 2026".
  static String longDay(DateTime d) => '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]} ${d.year}';

  static String duration(int seconds) {
    final m = (seconds / 60).round();
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '$h h' : '$h h $r min';
  }

  static bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
}
