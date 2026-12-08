import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../companion/insights/insight_engine.dart';
import '../companion/memory/memory_consolidator.dart';
import '../core/database/app_database.dart';
import '../core/models/graph.dart';
import '../core/utils/time_utils.dart';
import '../data/auth_service.dart';
import '../data/companion_repository.dart';
import '../data/fastapi_client.dart';
import '../data/feedback_service.dart';
import '../data/graph_repository.dart';
import '../data/settings_store.dart';
import '../data/sync_service.dart';
import '../ingestion/adapters/native_bridge.dart';
import '../ingestion/ingestion_service.dart';
import '../pipeline/pipeline_orchestrator.dart';

// ---------------------------------------------------------------- bootstrap

/// Overridden in `main` with the opened, encrypted database.
final appDatabaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError('appDatabaseProvider must be overridden'));

/// Overridden in `main` with the settings loaded before the first frame.
final initialSettingsProvider = Provider<AppSettings>((ref) => const AppSettings());

/// Overridden in `main`: the latest day that has data, else today.
final initialDayProvider = Provider<DateTime>((ref) => TimeUtils.dayStart(DateTime.now()));

// ------------------------------------------------------------- repositories

final graphRepositoryProvider = Provider<GraphRepository>((ref) => GraphRepository(ref.watch(appDatabaseProvider)));

final companionRepositoryProvider = Provider<CompanionRepository>((ref) => CompanionRepository(ref.watch(appDatabaseProvider)));

final pipelineProvider = Provider<PipelineOrchestrator>((ref) => PipelineOrchestrator(ref.watch(graphRepositoryProvider)));

final nativeBridgeProvider = Provider<NativeBridge>((ref) => NativeBridge());

final ingestionProvider = Provider<IngestionService>((ref) => IngestionService(
      bridge: ref.watch(nativeBridgeProvider),
      graph: ref.watch(graphRepositoryProvider),
      companion: ref.watch(companionRepositoryProvider),
      pipeline: ref.watch(pipelineProvider),
    ));

final feedbackProvider = Provider<FeedbackService>((ref) => FeedbackService(
      ref.watch(graphRepositoryProvider),
      ref.watch(companionRepositoryProvider),
      ref.watch(pipelineProvider),
    ));

final syncServiceProvider = Provider<SyncService>((ref) => SyncService(
      ref.watch(graphRepositoryProvider),
      ref.watch(companionRepositoryProvider),
    ));

final authServiceProvider = Provider<AuthService>((ref) => AuthService(ref.watch(appDatabaseProvider).keys));

// ----------------------------------------------------------------- settings

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.read(initialSettingsProvider);

  Future<void> update(AppSettings next) async {
    state = next;
    await SettingsStore(ref.read(companionRepositoryProvider)).save(next);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// The cloud client exists only when cloud mode is on and configured. Null means "stay local".
final apiClientProvider = Provider<FastApiClient?>((ref) {
  final s = ref.watch(settingsProvider);
  if (!s.cloudEnabled || !s.cloudConfigured) return null;
  final auth = ref.watch(authServiceProvider);
  final client = FastApiClient(
    baseUrl: s.apiBaseUrl,
    tokenProvider: () => auth.accessToken(s.supabaseUrl, s.supabaseAnonKey),
  );
  ref.onDispose(client.close);
  return client;
});

// --------------------------------------------------------------- data state

/// Bumped whenever the graph changes so every dependent query reloads.
class DataVersion extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

final dataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);

class SelectedDay extends Notifier<DateTime> {
  @override
  DateTime build() => ref.read(initialDayProvider);

  void set(DateTime d) => state = TimeUtils.dayStart(d);

  void shift(int days) => state = DateTime(state.year, state.month, state.day + days);
}

final selectedDayProvider = NotifierProvider<SelectedDay, DateTime>(SelectedDay.new);

/// The graph of the selected local day.
final dayGraphProvider = FutureProvider<DayGraph>((ref) async {
  ref.watch(dataVersionProvider);
  final day = ref.watch(selectedDayProvider);
  final t0 = TimeUtils.toEpoch(TimeUtils.dayStart(day));
  final t1 = TimeUtils.toEpoch(TimeUtils.nextDay(day));
  return ref.watch(graphRepositoryProvider).loadGraph(t0, t1);
});

/// Roughly the last 30 days up to the end of the selected day (insights, advisors, memory).
final recentGraphProvider = FutureProvider<DayGraph>((ref) async {
  ref.watch(dataVersionProvider);
  final day = ref.watch(selectedDayProvider);
  final t1 = TimeUtils.toEpoch(TimeUtils.nextDay(day));
  final t0 = TimeUtils.toEpoch(DateTime(day.year, day.month, day.day - 30));
  return ref.watch(graphRepositoryProvider).loadGraph(t0, t1);
});

/// A long window for the Ask engine.
final askGraphProvider = FutureProvider<DayGraph>((ref) async {
  ref.watch(dataVersionProvider);
  final now = DateTime.now();
  final t1 = TimeUtils.toEpoch(DateTime(now.year, now.month, now.day + 1));
  final t0 = TimeUtils.toEpoch(DateTime(now.year, now.month, now.day - 365));
  return ref.watch(graphRepositoryProvider).loadGraph(t0, t1);
});

final daysWithEventsProvider = FutureProvider<List<int>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(graphRepositoryProvider).daysWithEvents();
});

final hasDataProvider = FutureProvider<bool>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(graphRepositoryProvider).hasAnyData();
});

// ------------------------------------------------------------------ companion

final insightsProvider = FutureProvider<List<Insight>>((ref) async {
  final g = await ref.watch(recentGraphProvider.future);
  final shown = await ref.watch(companionRepositoryProvider).kvWithPrefix('insight.shown.');
  final last = {
    for (final e in shown.entries)
      if (int.tryParse(e.value) != null) e.key.substring('insight.shown.'.length): int.parse(e.value),
  };
  return InsightEngine.compute(g, DateTime.now(), last);
});

/// Memory facts. Proposals are generated from repeated, evidenced patterns and saved as
/// "proposed": nothing is remembered until the person confirms it.
final memoryFactsProvider = FutureProvider<List<MemoryFact>>((ref) async {
  ref.watch(dataVersionProvider);
  final repo = ref.watch(companionRepositoryProvider);
  final g = await ref.watch(recentGraphProvider.future);
  final existing = await repo.facts();
  final proposals = MemoryConsolidator.propose(g, existing, TimeUtils.nowEpoch());
  if (proposals.isNotEmpty) await repo.upsertFacts(proposals);
  return [
    for (final f in await repo.facts())
      if (f.userConfirmed != -1) f,
  ];
});

final journalProvider = FutureProvider<List<JournalEntry>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(companionRepositoryProvider).journal();
});

final sourceStatusProvider = FutureProvider<Map<String, String>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(ingestionProvider).statuses();
});

final sourceCountsProvider = FutureProvider<Map<String, int>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(graphRepositoryProvider).countBySource();
});

final auditLogProvider = FutureProvider<List<AuditEntry>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(companionRepositoryProvider).auditLog();
});

final signedInEmailProvider = FutureProvider<String?>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(authServiceProvider).email();
});
