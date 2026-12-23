enum Appearance { system, light, dark }

typedef Settings = ({Appearance appearance, String locale, String currency});

abstract interface class SettingsRepository {
  Stream<Settings> watch();
  Future<void> setAppearance(Appearance appearance);
}
