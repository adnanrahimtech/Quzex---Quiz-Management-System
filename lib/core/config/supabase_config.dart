class SupabaseConfig {
  SupabaseConfig._();

  // Paste the Project URL and publishable key from Supabase here.
  // Example URL: https://your-project-ref.supabase.co
  // The publishable key typically starts with sb_publishable_.
  static const _savedUrl = 'https://xxsdiwtlhghuvlzyjmly.supabase.co';
  static const _savedPublishableKey = 'sb_publishable_r1vVW2mJOWrBFemR032Zmw_AfstbsGY';

  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: _savedUrl,
  );
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: _savedPublishableKey,
  );
}
