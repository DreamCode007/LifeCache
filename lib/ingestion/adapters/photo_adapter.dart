import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import '../../core/utils/hash_utils.dart';
import 'normalizer.dart';
import 'source_adapter.dart';

/// Photo and screenshot metadata. Pixels never leave the gallery: only time, place and (on device)
/// labels or OCR text are read.
class PhotoAdapter extends SourceAdapter {
  PhotoAdapter(super.bridge);

  @override
  String get source => Sources.photo;

  @override
  Future<List<Signal>> collect(int sinceMs, int untilMs) async {
    final rows = await bridge.list('getPhotoMetadata', sinceMs, untilMs);
    final out = <Signal>[];
    for (final r in rows) {
      final id = strOf(r['id']);
      final taken = intOf(r['takenMs']);
      if (id == null || taken == null) continue;
      final lat = numOf(r['lat']);
      final lon = numOf(r['lon']);
      final hasGeo = lat != null && lon != null;
      final labels = [for (final l in (r['labels'] as List? ?? const [])) l.toString()];
      final isShot = r['isScreenshot'] == true;
      final ocr = strOf(r['ocrText']);
      final uri = strOf(r['uri']);
      if (isShot && ocr != null) {
        out.add(Normalizer.build(
          source: Sources.screenshot, kind: 'ocr', tStartMs: taken, sigmaS: 5, key: id,
          text: ocr.length > 500 ? ocr.substring(0, 500) : ocr, uri: uri,
        ));
        continue;
      }
      out.add(Normalizer.build(
        source: Sources.photo,
        kind: 'exif',
        tStartMs: taken,
        sigmaS: 60,
        key: id,
        lat: hasGeo ? lat : null,
        lon: hasGeo ? lon : null,
        locSigmaM: hasGeo ? (numOf(r['accuracyM']) ?? 50.0) : null,
        text: labels.join(' '),
        payload: {'file_id': id, if (labels.isNotEmpty) 'entities': labels},
        uri: uri,
      ));
      final modified = intOf(r['modifiedMs']);
      if (modified != null && (modified - taken).abs() > 120000) {
        out.add(Normalizer.build(
          source: Sources.photo, kind: 'mtime', tStartMs: modified, sigmaS: 3600, key: '$id#mtime',
          payload: {'refers_to': stableId('s', [Sources.photo, 'exif', id])},
        ));
      }
    }
    return out;
  }
}
