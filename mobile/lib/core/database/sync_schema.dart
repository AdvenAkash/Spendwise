import 'package:drift/drift.dart';

const syncKinds = [
  'categories',
  'accounts',
  'recurring_rules',
  'budgets',
  'transactions',
];

Future<void> createSyncSchema(GeneratedDatabase db) async {
  await db.customStatement('''CREATE TABLE IF NOT EXISTS sync_state(
 singleton INTEGER PRIMARY KEY CHECK(singleton=1), owner TEXT NOT NULL,
 local_id TEXT NOT NULL REFERENCES profiles(id), cursor INTEGER NOT NULL DEFAULT 0,
 applying INTEGER NOT NULL DEFAULT 0, completed INTEGER)''');
  await db.customStatement('''CREATE TABLE IF NOT EXISTS sync_queue(
 kind TEXT NOT NULL,id TEXT NOT NULL,revision INTEGER NOT NULL DEFAULT 1,
 frozen TEXT, conflict TEXT,PRIMARY KEY(kind,id))''');
  await db.customStatement('''CREATE TABLE IF NOT EXISTS sync_versions(
 kind TEXT NOT NULL,id TEXT NOT NULL,remote_id TEXT NOT NULL,version INTEGER NOT NULL,
 PRIMARY KEY(kind,id), UNIQUE(kind,remote_id))''');
  for (final kind in syncKinds) {
    for (final event in ['INSERT', 'UPDATE']) {
      await db.customStatement(
        '''CREATE TRIGGER IF NOT EXISTS queue_${kind}_$event AFTER $event ON $kind
 WHEN EXISTS(SELECT 1 FROM sync_state WHERE applying=0 AND local_id=NEW.user_id)
 BEGIN INSERT INTO sync_queue(kind,id) VALUES('$kind',NEW.id)
 ON CONFLICT(kind,id) DO UPDATE SET revision=revision+1,
 conflict=CASE WHEN json_extract(conflict,'\$.status')='rejected' THEN NULL ELSE conflict END;
 END''',
      );
    }
  }
}
