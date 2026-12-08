import 'package:flutter/material.dart';

import '../../core/models/enums.dart';

IconData iconForSource(String source) => switch (source) {
      Sources.photo => Icons.photo_camera_rounded,
      Sources.screenshot => Icons.screenshot_rounded,
      Sources.audio => Icons.mic_rounded,
      Sources.location => Icons.place_rounded,
      Sources.calendar => Icons.event_rounded,
      Sources.message => Icons.chat_bubble_rounded,
      Sources.usage => Icons.apps_rounded,
      Sources.document => Icons.description_rounded,
      Sources.health => Icons.favorite_rounded,
      Sources.journal => Icons.edit_note_rounded,
      Sources.user => Icons.person_rounded,
      _ => Icons.circle,
    };

IconData iconForEventKind(String kind) => switch (kind) {
      EventKind.visit => Icons.place_rounded,
      EventKind.arrival => Icons.login_rounded,
      EventKind.departure => Icons.logout_rounded,
      EventKind.workSession => Icons.laptop_mac_rounded,
      EventKind.speech => Icons.record_voice_over_rounded,
      EventKind.presentation => Icons.slideshow_rounded,
      EventKind.meeting => Icons.groups_rounded,
      EventKind.classKind => Icons.school_rounded,
      EventKind.meal => Icons.restaurant_rounded,
      EventKind.workout => Icons.directions_run_rounded,
      EventKind.share => Icons.ios_share_rounded,
      _ => Icons.bolt_rounded,
    };
