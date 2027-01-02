import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendwise/core/database/database.dart';
import '../data/local_settings.dart';
import '../domain/settings.dart';

final activeLedger = Provider((ref) => '');
final databaseProvider = Provider((ref) {
  final db = AppDatabase.local(ref.watch(activeLedger));
  ref.onDispose(() => unawaited(db.close()));
  return db;
});
final repositoryProvider = Provider<SettingsRepository>(
  (ref) => LocalSettings(ref.watch(databaseProvider)),
);
final settingsProvider = StreamProvider<Settings>(
  (ref) => ref.watch(repositoryProvider).watch(),
  retry: (_, _) => null,
);
