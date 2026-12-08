import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/utils/time_utils.dart';
import 'data/companion_repository.dart';
import 'data/graph_repository.dart';
import 'data/settings_store.dart';
import 'providers/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent));

  // Open the encrypted database and read everything the first frame needs.
  final db = await AppDatabase.open();
  final settings = await SettingsStore(CompanionRepository(db)).load();
  final days = await GraphRepository(db).daysWithEvents();
  final today = TimeUtils.dayStart(DateTime.now());
  // Start on the newest day that has data; with no data, start on today.
  final initialDay = days.isEmpty ? today : TimeUtils.dayStart(TimeUtils.toDate(days.first));

  runApp(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      initialSettingsProvider.overrideWithValue(settings),
      initialDayProvider.overrideWithValue(initialDay),
    ],
    child: const LifeCacheApp(),
  ));
}
