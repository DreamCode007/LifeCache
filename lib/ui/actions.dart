import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/time_utils.dart';
import '../ingestion/synthetic/demo_data.dart';
import '../providers/providers.dart';

/// Shared actions used by several screens.
abstract final class AppActions {
  static Future<void> loadDemo(WidgetRef ref) async {
    await ref.read(ingestionProvider).loadDemo();
    ref.read(selectedDayProvider.notifier).set(DemoData.goldenDate);
    ref.read(dataVersionProvider.notifier).bump();
  }

  static Future<void> clearDemo(WidgetRef ref) async {
    await ref.read(ingestionProvider).clearDemo();
    final days = await ref.read(graphRepositoryProvider).daysWithEvents();
    ref.read(selectedDayProvider.notifier).set(days.isEmpty ? DateTime.now() : TimeUtils.toDate(days.first));
    ref.read(dataVersionProvider.notifier).bump();
  }
}
