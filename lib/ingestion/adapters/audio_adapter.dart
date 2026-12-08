import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import 'normalizer.dart';
import 'source_adapter.dart';

/// Voice notes. A recording is an interval; its transcript (if the device produced one) is text.
class AudioAdapter extends SourceAdapter {
  AudioAdapter(super.bridge);

  @override
  String get source => Sources.audio;

  @override
  Future<List<Signal>> collect(int sinceMs, int untilMs) async {
    final out = <Signal>[];
    for (final r in await bridge.list('getVoiceNotes', sinceMs, untilMs)) {
      final id = strOf(r['id']);
      final s = intOf(r['startMs']);
      final e = intOf(r['endMs']);
      if (id == null || s == null || e == null) continue;
      final transcript = strOf(r['transcript']);
      out.add(Normalizer.build(
        source: Sources.audio,
        kind: transcript != null ? 'transcript' : 'voice_note',
        tStartMs: s,
        tEndMs: e,
        sigmaS: 20,
        key: id,
        text: transcript ?? '',
        uri: strOf(r['uri']),
      ));
    }
    return out;
  }
}
