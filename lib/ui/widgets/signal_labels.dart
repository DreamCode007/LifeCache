import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import '../../core/utils/time_utils.dart';

/// Plain-language names for raw signals (what the person sees in the evidence drawer).
String signalTitle(Signal s) {
  switch ('${s.source}:${s.kind}') {
    case 'photo:exif':
      return 'Photo taken';
    case 'photo:mtime':
      return 'Photo file modified';
    case 'screenshot:ocr':
      return 'Screenshot';
    case 'audio:transcript':
      return 'Voice note (transcribed)';
    case 'audio:voice_note':
      return 'Voice note';
    case 'location:stay_point':
      return 'Stayed at ${s.payloadString('place_name') ?? 'a place'}';
    case 'location:gps_fix':
      return 'Location fix';
    case 'calendar:event_intent':
      return 'Calendar: ${s.payloadString('title') ?? 'entry'}';
    case 'usage:app_session':
      return 'Used ${s.payloadString('app') ?? 'an app'}';
    case 'document:share':
      return 'Shared ${s.payloadString('doc') ?? 'a document'}';
    case 'message:chat':
      return 'Message sent';
    case 'journal:self_report':
      return 'Your note';
  }
  if (s.source == Sources.user) {
    return switch (s.kind) {
      FeedbackKind.confirmEvent => 'You confirmed this',
      FeedbackKind.resolveContradiction => 'You settled a conflict',
      _ => 'Your feedback',
    };
  }
  return '${Sources.label(s.source)} · ${s.kind}';
}

/// A short, human line about the signal's content (never raw file data).
String signalDetail(Signal s) {
  final parts = <String>[];
  if (s.text.isNotEmpty && s.source != Sources.usage && s.source != Sources.calendar) {
    parts.add(s.text.length > 90 ? '${s.text.substring(0, 90)}…' : s.text);
  }
  final loc = s.payloadString('location');
  if (loc != null) parts.add(loc);
  final target = s.payloadString('target');
  if (target != null) parts.add('to $target');
  return parts.join(' · ');
}

String signalTime(Signal s) {
  final a = TimeUtils.hhmm(s.tStart);
  if (s.tEnd > s.tStart) return '$a–${TimeUtils.hhmm(s.tEnd)}';
  return a;
}

String sigmaLabel(double sigmaS) {
  if (sigmaS <= 0) return 'exact';
  if (sigmaS < 90) return '±${sigmaS.round()} s';
  return '±${(sigmaS / 60).round()} min';
}
