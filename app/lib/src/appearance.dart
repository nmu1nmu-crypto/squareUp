import 'package:material_ui/material_ui.dart';

import 'data/local_prefs.dart';

/// Light, dark, or follow the phone. Saved on this phone only.
class Appearance extends ValueNotifier<ThemeMode> {
  Appearance([super.value = ThemeMode.system]);

  /// Loads the saved choice (system if none).
  static Future<Appearance> load() async =>
      Appearance(await LocalPrefs.themeMode());

  Future<void> set(ThemeMode mode) async {
    value = mode;
    await LocalPrefs.setThemeMode(mode);
  }
}

extension ThemeModeLabel on ThemeMode {
  String get label => switch (this) {
    ThemeMode.system => 'System',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };
}
