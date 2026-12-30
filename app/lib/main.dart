import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/app.dart';
import 'src/appearance.dart';
import 'src/auth/auth_service.dart';
import 'src/config.dart';
import 'src/data/demo_repository.dart';
import 'src/data/saved_copy.dart';
import 'src/data/supabase_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // In release builds a broken widget is drawn as a blank grey box, which
  // can blank a whole screen. Say what went wrong instead, so a screenshot
  // tells us what to fix.
  ErrorWidget.builder = (details) => Material(
    color: Colors.transparent,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        'Something went wrong showing this. Please send us a screenshot.\n\n'
        '${details.exceptionAsString()}',
        style: const TextStyle(color: Color(0xFFFF8A9B), fontSize: 13),
      ),
    ),
  );
  final appearance = await Appearance.load();

  if (AppConfig.hasBackend) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabasePublishableKey,
    );
    final client = Supabase.instance.client;
    final repository = SupabaseRepository(client, saved: SavedCopy.forDevice());
    await repository.restoreSaved();
    runApp(
      SquaredApp(
        auth: SupabaseAuthService(client),
        repository: repository,
        appearance: appearance,
      ),
    );
  } else {
    // No keys yet: run on sample data so the app can be tried right away.
    runApp(
      SquaredApp(
        auth: DemoAuthService(),
        repository: DemoRepository(
          settleCurrency: currencyForCountry(
            WidgetsBinding.instance.platformDispatcher.locale.countryCode,
          ),
        ),
        appearance: appearance,
      ),
    );
  }
}
