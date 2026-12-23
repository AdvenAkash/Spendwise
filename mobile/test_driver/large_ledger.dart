// A separate entry point for on-device release profiling. No production data.
import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendwise/app/app.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:spendwise/features/settings/presentation/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Only the isolated QA entry point reports timings. No field values are logged.
  WidgetsBinding.instance.addTimingsCallback((frames) {
    final samples = frames.map(
      (frame) =>
          '${frame.buildDuration.inMicroseconds}/${frame.rasterDuration.inMicroseconds}',
    );
    debugPrint('SpendwiseQA build/raster us ${samples.join(" ")}');
  });
  final worker = await DriftIsolate.spawn(() => NativeDatabase.memory());
  final db = AppDatabase(await worker.connect());
  await seedLargeLedger(db);
  runApp(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const Spendwise(),
    ),
  );
}

Future<void> seedLargeLedger(AppDatabase db) async {
  final owner = (await db.select(db.profiles).getSingle()).id;
  final category = (await db.select(db.categories).get())
      .firstWhere((c) => c.transactionType == 'expense')
      .id;
  final now = DateTime.now().millisecondsSinceEpoch;
  await db.transaction(() async {
    for (final name in ['Wallet', 'Bank']) {
      await db.customStatement(
        "INSERT INTO accounts VALUES(?,?,?,'cash',10000000,'INR','cash',123,0,?,?)",
        [name, owner, name, now, now],
      );
    }
    await db.customStatement(
      '''
      WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<10000)
      INSERT INTO transactions(id,user_id,account_id,category_id,transaction_type,
        amount_minor,currency,title,transaction_date,created_at,updated_at)
      SELECT 'qa-'||x,?,CASE WHEN x%2=0 THEN 'Bank' ELSE 'Wallet' END,?,
        'expense',x,'INR','Test entry '||x,?-x*3600000,?-x,?-x FROM n
    ''',
      [owner, category, now, now, now],
    );
  });
}
