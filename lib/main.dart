import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final url = SupabaseConfig.url.trim();
  final key = SupabaseConfig.publishableKey.trim();
  if (url.isEmpty || key.isEmpty) {
    runApp(const MaterialApp(home: ConfigurationScreen()));
    return;
  }
  try {
    final openedInvitation = kIsWeb && _hasInvitationCallback(Uri.base);
    await Supabase.initialize(url: url, publishableKey: key);
    // Supabase clears callback parameters after successfully consuming the link.
    final acceptedInvitation =
        openedInvitation &&
        !_hasInvitationCallback(Uri.base) &&
        Supabase.instance.client.auth.currentSession != null;
    runApp(
      ProviderScope(child: QuizApp(acceptedInvitation: acceptedInvitation)),
    );
  } catch (error) {
    runApp(MaterialApp(home: ConfigurationScreen(error: error.toString())));
  }
}

bool _hasInvitationCallback(Uri uri) {
  final fragment = Uri.splitQueryString(uri.fragment);
  final type = fragment['type'] ?? uri.queryParameters['type'];
  return type == 'invite' &&
      (fragment.containsKey('access_token') ||
          uri.queryParameters.containsKey('access_token') ||
          uri.queryParameters.containsKey('code'));
}

class ConfigurationScreen extends StatelessWidget {
  const ConfigurationScreen({super.key, this.error});
  final String? error;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.school_rounded,
                size: 64,
                color: Color(0xff4f46e5),
              ),
              const SizedBox(height: 24),
              Text(
                'Connect your workspace',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              Text(
                error == null
                    ? 'Add your Supabase project URL and publishable key in '
                          'lib/core/config/supabase_config.dart, then stop and '
                          'restart the app.'
                    : 'Supabase could not be initialized: $error',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
