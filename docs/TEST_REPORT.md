# Test report

Environment: Windows, Flutter 3.47.1 stable, Dart 3.13.1, and disposable PostgreSQL 18. Hosted Supabase, the Edge runtime, and an SMTP service require separate testing.

## Teacher class catalog

- All 20 Flutter widget tests passed and Dart analysis reported no issues. The navigation regression opens two sections of the same grade and verifies each subject’s assignment label and Back navigation.
- Isolated PostgreSQL 18 applied migrations 001–009 and passed SQL suites 002–005. The teacher catalog test verifies exact class and subject assignment labels, visibility of unstaffed and inactive subjects, and denial of access for unrelated users or classes.

## Android Back navigation

- All 19 Flutter widget tests passed. The navigation checks cover Android-style Back through drawers, class details, visited sections and registration. A focused run also simulated canceled and completed Back gestures through Flutter’s platform channel.
- Quiz tests check that Back waits for pending answers to save, leaves the attempt open when a save fails, and returns to the quiz details after a successful save. Submitting still returns to the quiz list.
- Built the updated Android debug APK and verified its signature and ARM64 and x86-64 runtime libraries. The navigation checks simulated Android Back in Flutter. A physical-device run was unavailable.

## Class subjects

- All 14 Flutter widget tests passed. New coverage verifies that class creation opens subject management, admins can add subjects and assign teachers, and students see active subjects grouped by enrolled class. Publishing tests verify that changing the subject limits the class choices, and that a rejected publish preserves the selection.
- `dart analyze lib test` reported no issues.
- The Flutter web release built successfully.
- A disposable PostgreSQL 18 database applied migrations 001–008 and passed SQL suites 002–004. The new suite verifies who can read and manage class subjects, quiz publication for the selected class and subject, and rollback of a rejected publish. A separate upgrade fixture confirmed backfill from both teacher assignments and historical quiz audiences.

## Delivery review

- A widget test reproduced the student dashboard error with the old query and verified the corrected request. It checks assigned and open quiz counts, recent results and retry after an API error.
- All nine Flutter widget tests passed. They cover account registration and sign-in validation, subject and question dialogs, student quiz filters, saving the last answer before submission, and recovering from a failed submission at expiry. The widget tests use simulated Supabase responses.
- Migrations `001` through `007` applied to disposable PostgreSQL 18 with Supabase system-schema fixtures. [`002_account_onboarding.sql`](../supabase/tests/002_account_onboarding.sql) and [`003_quiz_workflow_integrity.sql`](../supabase/tests/003_quiz_workflow_integrity.sql) passed. The latter exercises draft ownership, atomic question saves and draft deletion, result schedules, notifications, and answer review availability.
- Separate PostgreSQL connections attempted the same quiz start and submission concurrently. The database retained one attempt and one result, and the attempt limit still applied.
- The Flutter web release compiled successfully with `flutter build web --release --no-wasm-dry-run`.
- Android resource linking passed after the splash background was moved into an Android color resource.
- An ARM64 Android debug APK built with the installed NDK and a workspace-local copy of SDK CMake 3.22.1. Its debug signature and ARM64 native libraries were verified. Device testing and production signing remain delivery checks.

## Earlier checks

- `flutter pub get`: passed; dependencies resolved.
- `dart format .`: passed; all Dart files formatted.
- `flutter analyze`: passed with no issues after automatic style fixes.
- Flutter widget tests passed for missing configuration and the Student/Teacher role selection and registration validation.
- Migration `006_account_onboarding.sql` and `supabase/tests/002_account_onboarding.sql` passed on disposable PostgreSQL with Supabase system-schema fixtures. The checks covered pending accounts, verified signup, admin-only approvals, protected profile details, class requests, and teacher roster isolation.
- A local PostgreSQL regression check also passed for teacher quiz publication, student submission, grading, and released-result visibility after migration 006.
- The invitation handler passed a local mocked test for authorization, input checks, successful invitations, duplicate email, and approval failure after an invitation.
- The current onboarding and profile screens compiled in a Flutter web release build.
- `flutter build web --release` and a subsequent `flutter build web --release --no-wasm-dry-run`: passed without Supabase Dart defines; the resulting build displays the configuration screen until rebuilt with project values. This build is not evidence that live services work.
- `flutter build apk --release`: failed during Gradle startup with `java.io.IOException: Unable to establish loopback connection`. No APK was produced. Investigate the local Java/Gradle networking environment and Android SDK, then configure private release signing and retry.

## Not verified

The full `supabase/tests/001_quiz_security.sql` suite requires an isolated Supabase environment with pgTAP. The local PostgreSQL setup did not have that extension. Hosted API behavior and policies need verification in the target project's configuration.

No live login, email verification or recovery, teacher provisioning, student enrollment, quiz publication, attempt saving/resumption, manual grading, result publication, PDF printing, storage upload, Android device or browser end-to-end integration tests were performed. Test all of these with separate accounts in a disposable project. There is no background expiry worker; reconnecting to results reconciles the student's expired attempts. There is no configured background push service.
