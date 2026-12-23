import 'package:drift/drift.dart';
import 'package:spendwise/core/database/database.dart';
import '../domain/settings.dart';

class LocalSettings implements SettingsRepository {
  LocalSettings(this.db);
  final AppDatabase db;
  @override
  Stream<Settings> watch() => db
      .customSelect(
        'SELECT theme,locale,default_currency FROM preferences JOIN profiles ON profile_id=profiles.id',
        readsFrom: {db.preferences, db.profiles},
      )
      .watchSingle()
      .map(
        (row) => (
          appearance: Appearance.values.byName(row.read<String>('theme')),
          locale: row.read<String>('locale'),
          currency: row.read<String>('default_currency'),
        ),
      );
  @override
  Future<void> setAppearance(Appearance appearance) async {
    final count = await db.customUpdate(
      'UPDATE preferences SET theme=? WHERE singleton=1',
      variables: [Variable.withString(appearance.name)],
      updates: {db.preferences},
    );
    if (count != 1) throw StateError('Missing preferences');
  }
}
