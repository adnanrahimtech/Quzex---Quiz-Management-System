<<<<<<< HEAD
# Quiz Management System

An Android and web assessment application built with Flutter and Supabase. It provides one sign-in, administrator-approved Student and Teacher accounts, course rosters, quiz drafts, timed attempts, and server-side grading. See **Known limitations** before using it with real student records.

## Stack and architecture

- Flutter 3.47.1 / Dart 3.13.1, Material 3, Riverpod, GoRouter and Shared Preferences.
- Supabase Auth, PostgreSQL, row-level security, RPC functions and private Storage buckets.
- PDF and Printing support student result export. FL Chart is a dependency; charts are not yet implemented in the screens.
- Auth owns identities; application profiles store roles. PostgreSQL controls access, attempts, deadlines, grading and publication. Flutter uses only a project URL and publishable key.

The administrator manages academic records; the teacher creates quizzes for assigned classes; the student answers an authorized quiz and sees released results. The client is not the authorization boundary. See [architecture](docs/SYSTEM_ARCHITECTURE.md), [database schema](docs/DATABASE_SCHEMA.md), [security](docs/SECURITY.md), and [user guide](docs/USER_GUIDE.md).

```text
lib/                 Application, theme and feature screens
android/, web/       Platform projects
supabase/migrations/ Schema, functions, triggers, policies and storage
supabase/seed.sql    Optional fictional development records
supabase/tests/      Database test scripts, where present
test/                Flutter widget tests
docs/                Setup, schema, security, architecture and test report
tools/               Source for the original app icon
```

## Setup

1. Install Flutter and confirm `flutter doctor`. Android builds additionally require Android Studio, the Android SDK and NDK, SDK CMake 3.22.1, Java and platform licenses. Web builds require Flutter web support.
2. Create a new Supabase project. In the dashboard's project connection/API settings copy the **Project URL** and **publishable key**. These values are intentionally public to clients. Never use a secret key, service-role key or database password in Flutter or source control.
3. Follow [database setup](docs/DATABASE_SETUP.md) to install the base migrations, create the first administrator, apply migrations 006 through 009, and configure the invitation function and email links.
4. In [supabase_config.dart](lib/core/config/supabase_config.dart), paste your project URL into `_savedUrl` and your publishable key into `_savedPublishableKey`. From the repository root, run:

   ```sh
   flutter pub get
   flutter run -d chrome
   ```

   Web development uses `http://localhost:3000`. Use `-d` to choose an Android device. After changing the saved values, stop the app and run it again. For a temporary override, pass both `--dart-define=SUPABASE_URL=...` and `--dart-define=SUPABASE_PUBLISHABLE_KEY=...` from the same Supabase project.
5. Configure authentication site and redirect URLs in Supabase. Email verification and recovery links must be tested on the chosen platform. Android deep links are not yet configured; use a properly configured web redirect or implement and verify app links before relying on Android recovery.

## Checks and builds

```sh
dart format lib test
dart analyze lib test
flutter test test
flutter build web --release
flutter build apk --release
```

For a distributable APK, configure a private signing key outside the repository and secure its credentials. The project deliberately does not include production signing material. [Test report](docs/TEST_REPORT.md) records what was actually run. Run the Supabase security tests only on an isolated test project and validate concurrency and policies with distinct user identities before deployment.

Run `./tools/package_source.ps1` in PowerShell to create a delivery ZIP. It includes the current Flutter source, SQL migrations, tests and setup guides. The archived configuration starts with empty Supabase project settings. Follow the [delivery checks](docs/USER_GUIDE.md#delivery-checks) before submitting the archive or demonstrating the application.

## Known limitations

The hosted Supabase configuration, real email delivery, Android email links, and full end-to-end behavior require testing in your project. Production use also requires a security and privacy review for your institution.

Account deletion, monitored production rate limits, background expiry, push delivery and offline answer synchronization remain open. Expired attempts are finalized when an owner reconnects. The original brief also includes a question bank, question editing/import, institutional reports and analytics, announcements, and additional dashboard metrics. Those features and large-data pagination are incomplete.

If the app shows **Connect your workspace**, check both values in `supabase_config.dart` and restart it. An account-loading error may mean missing migrations, connectivity or a suspended profile. A missing quiz may mean no enrollment, no assignment or an unpublished quiz. An Android build failure may indicate incomplete SDK or Java setup. See the [setup guide](docs/DATABASE_SETUP.md) for database setup.
=======
# Quzex---Quiz-Management-System
>>>>>>> a988c1c92891b1cd26c646f7c2c9bdb1d83e5aa1
