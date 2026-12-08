import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../core/utils/time_utils.dart';

/// Seeded demo data: the golden day (Thursday 19 Nov 2026) plus three earlier Thursdays so that
/// pattern insights and memory proposals have something to be built from.
///
/// All values are synthetic. Nothing here is read from the device.
abstract final class DemoData {
  static const double campusLat = 37.7749;
  static const double campusLon = -122.4194;
  static const double libraryLat = 37.7780;
  static const double libraryLon = -122.4150;

  static final DateTime goldenDate = DateTime(2026, 11, 19);

  static Signal _sig(
    String id,
    String source,
    String kind,
    int t0,
    int t1,
    double sigma, {
    String text = '',
    Map<String, Object?> payload = const {},
    double? lat,
    double? lon,
    double? locSigma,
  }) {
    final ents = payload['entities'];
    final extra = ents is List ? ents.map((e) => e.toString()).join(' ') : '';
    return Signal(
      id: id,
      source: source,
      kind: kind,
      tStart: t0,
      tEnd: t1,
      tSigmaS: sigma,
      lat: lat,
      lon: lon,
      locSigmaM: locSigma,
      text: text,
      payload: {...payload, 'embedding_model': PipelineEmbedModel.id, 'demo': true},
      contentHash: stableId('demo', [id, '$t0', '$t1']),
      embedding: embedText('$text $extra'),
      ingestedAt: t0,
    );
  }

  static int _t(DateTime day, int h, int m) => TimeUtils.toEpoch(DateTime(day.year, day.month, day.day, h, m));

  /// The nine signals of the golden scenario (ids follow the technical documentation).
  static List<Signal> goldenDay([DateTime? date]) {
    final d = date ?? goldenDate;
    int t(int h, int m) => _t(d, h, m);
    return [
      _sig('s_cal_1', Sources.calendar, 'event_intent', t(10, 0), t(11, 0), 60,
          text: 'Final Presentation Room 204',
          payload: {'title': 'Final Presentation', 'location': 'Room 204', 'noticed_at': t(8, 55)},
          lat: 37.7752, lon: -122.4189, locSigma: 20),
      _sig('s_gps_1', Sources.location, 'stay_point', t(9, 12), t(11, 15), 15,
          payload: {'place_name': 'Campus', 'n_fixes': 24}, lat: campusLat, lon: campusLon, locSigma: 12),
      _sig('s_app_1', Sources.usage, 'app_session', t(9, 40), t(10, 5), 5,
          text: 'Google Slides final_slides', payload: {'app': 'Google Slides', 'category': 'presentation'}),
      _sig('s_msg_1', Sources.message, 'chat', t(9, 58), t(9, 58), 5,
          text: 'I am outside Room 204', payload: {'thread': 'Project group', 'direction': 'sent'}),
      _sig('s_aud_1', Sources.audio, 'transcript', t(10, 7), t(10, 41), 20,
          text: 'Good morning everyone, today I will present our final project.',
          payload: {'speech_rate_wpm': 128, 'fillers_per_min': 3.0}),
      _sig('s_pho_1', Sources.photo, 'exif', t(10, 21), t(10, 21), 60,
          text: 'projector audience slides presentation',
          payload: {
            'camera': 'Pixel',
            'file': 'IMG_1021.jpg',
            'face_count': 12,
            'place_hint': 'Library',
            'entities': ['projector', 'audience', 'slides', 'presentation'],
          },
          lat: libraryLat, lon: libraryLon, locSigma: 50),
      _sig('s_doc_1', Sources.document, 'share', t(10, 45), t(10, 45), 10,
          text: 'final_slides.pdf shared to group',
          payload: {'doc': 'final_slides.pdf', 'account': 'student@college.edu', 'target': 'Project group'}),
      _sig('s_fil_1', Sources.photo, 'mtime', t(11, 2), t(11, 2), 3600,
          text: 'IMG_1021.jpg modified', payload: {'refers_to': 's_pho_1'}),
      _sig('s_gps_2', Sources.location, 'gps_fix', t(11, 15), t(11, 15), 20,
          lat: 37.7761, lon: -122.4170, locSigma: 15),
    ];
  }

  /// A quiet earlier Thursday: early preparation, an on-time talk, fewer filler words.
  static List<Signal> _rehearsalDay(DateTime d, int n, double fillers) {
    int t(int h, int m) => _t(d, h, m);
    final p = 'h$n';
    return [
      _sig('${p}_cal', Sources.calendar, 'event_intent', t(10, 0), t(11, 0), 60,
          text: 'Project Presentation Room 204',
          payload: {'title': 'Project Presentation', 'location': 'Room 204'},
          lat: 37.7752, lon: -122.4189, locSigma: 20),
      _sig('${p}_gps', Sources.location, 'stay_point', t(7, 45), t(11, 20), 15,
          payload: {'place_name': 'Campus'}, lat: campusLat, lon: campusLon, locSigma: 12),
      _sig('${p}_app', Sources.usage, 'app_session', t(7, 50), t(9, 55), 5,
          text: 'Google Slides project_review', payload: {'app': 'Google Slides', 'category': 'presentation'}),
      _sig('${p}_aud', Sources.audio, 'transcript', t(10, 0), t(10, 36), 20,
          text: 'Good morning everyone, here is this weeks project update.',
          payload: {'speech_rate_wpm': 138, 'fillers_per_min': fillers}),
      _sig('${p}_doc', Sources.document, 'share', t(10, 40), t(10, 40), 10,
          text: 'weekly_slides.pdf shared to group',
          payload: {'doc': 'weekly_slides.pdf', 'account': 'student@college.edu'}),
    ];
  }

  static List<Signal> history() => [
        ..._rehearsalDay(DateTime(2026, 10, 29), 1, 6.4),
        ..._rehearsalDay(DateTime(2026, 11, 5), 2, 5.9),
        ..._rehearsalDay(DateTime(2026, 11, 12), 3, 5.1),
      ];

  /// Golden day plus history.
  static List<Signal> all() => [...history(), ...goldenDay()];
}

/// Id of the embedding space the on-device hashing embedder writes.
abstract final class PipelineEmbedModel {
  static const String id = 'hash384-v1';
}
