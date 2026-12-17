import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/app.dart';
import 'src/auth/auth_service.dart';
import 'src/config.dart';
import 'src/data/demo_repository.dart';
import 'src/data/supabase_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (AppConfig.hasBackend) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabasePublishableKey,
    );
    final client = Supabase.instance.client;
    runApp(
      SquaredApp(
        auth: SupabaseAuthService(client),
        repository: SupabaseRepository(client),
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
      ),
    );
  }
}
