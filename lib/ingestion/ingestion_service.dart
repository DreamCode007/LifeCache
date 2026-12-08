import '../core/constants/app_config.dart';
import '../core/models/enums.dart';
import '../core/models/signal.dart';
import '../core/utils/time_utils.dart';
import '../data/companion_repository.dart';
import '../data/graph_repository.dart';
import '../pipeline/pipeline_orchestrator.dart';
import 'adapters/audio_adapter.dart';
import 'adapters/calendar_adapter.dart';
import 'adapters/health_adapter.dart';
import 'adapters/location_adapter.dart';
import 'adapters/native_bridge.dart';
import 'adapters/photo_adapter.dart';
import 'adapters/source_adapter.dart';
import 'adapters/usage_adapter.dart';
import 'synthetic/demo_data.dart';

class IngestResult {
  const IngestResult({required this.added, required this.perSource, required this.daysRebuilt});
  final int added;
  final Map<String, int> perSource;
  final int daysRebuilt;
}

/// Connects sources, reads new observations incrementally and keeps the graph up to date.
class IngestionService {
  IngestionService({
    required this.bridge,
    required GraphRepository graph,
    required CompanionRepository companion,
    required PipelineOrchestrator pipeline,
  })  : _graph = graph,
        _companion = companion,
        _pipeline = pipeline {
    adapters = {
      for (final a in <SourceAdapter>[
        PhotoAdapter(bridge),
        LocationAdapter(bridge),
        CalendarAdapter(bridge),
        AudioAdapter(bridge),
        UsageAdapter(bridge),
        HealthAdapter(bridge),
      ])
        a.source: a,
    };
  }

  final NativeBridge bridge;
  final GraphRepository _graph;
  final CompanionRepository _companion;
  final PipelineOrchestrator _pipeline;
  late final Map<String, SourceAdapter> adapters;
  bool _running = false;

  static String _enabledKey(String s) => 'source.enabled.$s';
  static String _cursorKey(String s) => 'cursor.$s';

  Future<bool> isEnabled(String source) async => (await _companion.getKv(_enabledKey(source))) == '1';

  Future<Map<String, String>> statuses() async {
    final out = <String, String>{};
    for (final s in Sources.connectable) {
      final enabled = await isEnabled(s);
      final perm = adapters[s] == null ? 'unsupported' : await adapters[s]!.permissionStatus();
      out[s] = enabled && perm == 'granted' ? 'on' : perm;
    }
    return out;
  }

  /// Ask for the permission (with the reason shown by the UI first), then enable and scan.
  Future<String> connect(String source) async {
    final adapter = adapters[source];
    if (adapter == null) return 'unsupported';
    var status = await adapter.permissionStatus();
    if (status != 'granted') status = await adapter.requestPermission();
    if (status == 'granted') {
      await _companion.setKv(_enabledKey(source), '1');
      await runOnce(sources: [source]);
    }
    return status;
  }

  Future<void> disconnect(String source) => _companion.setKv(_enabledKey(source), '0');

  /// Read everything new from the enabled sources and rebuild the affected days.
  Future<IngestResult> runOnce({List<String>? sources}) async {
    if (_running) return const IngestResult(added: 0, perSource: {}, daysRebuilt: 0);
    _running = true;
    try {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final collected = <Signal>[];
      final perSource = <String, int>{};
      for (final entry in adapters.entries) {
        if (sources != null && !sources.contains(entry.key)) continue;
        if (!await isEnabled(entry.key)) continue;
        if (await entry.value.permissionStatus() != 'granted') continue;
        final cursor = int.tryParse(await _companion.getKv(_cursorKey(entry.key)) ?? '');
        // Re-read a few hours before the cursor: ingestion is idempotent, so overlap is free.
        final since = cursor != null
            ? cursor - const Duration(hours: 6).inMilliseconds
            : nowMs - const Duration(days: AppConfig.initialLookbackDays).inMilliseconds;
        final got = await entry.value.collect(since, nowMs);
        perSource[entry.key] = got.length;
        collected.addAll(got);
        await _companion.setKv(_cursorKey(entry.key), '$nowMs');
      }
      final added = await _graph.insertSignals(collected);
      final days = PipelineOrchestrator.daysOf(collected);
      await _pipeline.rebuildDays(days);
      return IngestResult(added: added, perSource: perSource, daysRebuilt: days.length);
    } finally {
      _running = false;
    }
  }

  // -------------------------------------------------------------------- demo

  /// Seed the golden day and three earlier Thursdays. Everything is flagged as demo data.
  Future<int> loadDemo() async {
    final signals = DemoData.all();
    final added = await _graph.insertSignals(signals);
    await _pipeline.rebuildDays(PipelineOrchestrator.daysOf(signals));
    await _companion.setKv('demo.loaded', '1');
    return added;
  }

  Future<void> clearDemo() async {
    final days = await _graph.forgetDemo();
    await _pipeline.rebuildDays(days);
    await _companion.deleteKv('demo.loaded');
  }

  Future<bool> demoLoaded() async => (await _companion.getKv('demo.loaded')) == '1';

  static DateTime get demoDay => DemoData.goldenDate;

  Future<Set<int>> purgeSource(String source) async {
    final days = await _graph.forgetSource(source);
    await _companion.deleteKv(_cursorKey(source));
    await _pipeline.rebuildDays(days);
    return days;
  }

  /// "Today" is a sensible default; the demo day is used when there is nothing recent.
  static int todayStart() => TimeUtils.toEpoch(TimeUtils.dayStart(DateTime.now()));
}
