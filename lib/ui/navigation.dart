import 'package:flutter/material.dart';

import 'screens/event/event_detail_screen.dart';

/// Push helpers, so screens do not need to know about each other.
abstract final class Nav {
  static Future<void> openEvent(BuildContext context, String eventId, {int? dayEpoch}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EventDetailScreen(eventId: eventId)));

  static Future<T?> push<T>(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<T>(builder: (_) => screen));
}
