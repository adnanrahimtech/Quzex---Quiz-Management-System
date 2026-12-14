# Database setup

The files in `supabase/migrations` are a proposed Supabase PostgreSQL schema. They have not been applied or tested against a live project in this workspace. Use a new, non-production project and review them before use. Do not reset an existing project to try them. They depend on Supabase Auth and Storage schemas and cannot be run on plain PostgreSQL without those services.

1. Create a Supabase project, keep its database password private, and wait for provisioning. Enable email/password authentication and email confirmation in Auth settings; configure your site URL and allowed redirect URLs for verification and password recovery.
2. Apply the base migrations **once**, in filename order, from `001_schema.sql` through `005_storage_policies.sql`. Use a migration workflow against a fresh local development project, or paste each file in order into the SQL editor of a new, dedicated test project. For an existing partial installation, use the diagnostics and repair described below before proceeding to onboarding.
   Alternatively, for a new test project, run `supabase/SUPABASE_SQL_EDITOR.sql` once in the SQL Editor. It combines those same five files inside a transaction; do **not** also apply the separate migrations to the same database. SQL Editor execution does not record the files in Supabase migration history. The signup trigger creates profiles for new Auth users, not users who existed before it was installed.
3. The storage migration creates private `avatars` and `question-images` buckets and specifies size and MIME limits. Object names for avatars must start with the user UUID, followed by `/`. Question images must start with the quiz UUID, followed by `/`. Configure storage in the dashboard if the migration cannot create buckets with the available privileges.
4. Optional: apply `supabase/seed.sql` only in a disposable development project. It adds a fictional subject and class, without users or credentials. It is not a complete demonstration dataset.
5. On a new project, use **Authentication → Users** to create the first administrator's Auth account and verify its email before applying `006_account_onboarding.sql`. The base signup trigger creates an active student profile for this user. From SQL Editor, after checking the user's UUID, promote that profile.

   ```sql
   update public.profiles
   set role = 'admin'
   where id = '<verified-auth-user-uuid>'::uuid;
   ```

   This is a privileged bootstrap operation. Never place a service-role key or database password in the app. Verify that exactly one intended row was updated. Keep administrative access restricted and audit subsequent role changes.
6. Apply [`006_account_onboarding.sql`](../supabase/migrations/006_account_onboarding.sql) once. It keeps existing roles and records and changes future signups to pending requests. Only active administrators can approve account and class requests. An existing deployment with an active administrator can go directly to this step once the base migrations are in place.
7. Apply [`007_quiz_workflow_integrity.sql`](../supabase/migrations/007_quiz_workflow_integrity.sql). The current teacher quiz editor uses its question creation and draft deletion functions. If your database already has migration 006, start here. Apply the upgrade to a test project before running it on the database you use for a demonstration or delivery.
8. Apply [`008_class_subjects.sql`](../supabase/migrations/008_class_subjects.sql) once. If the project already has migration 007, start here. Migration 008 adds the class subject catalog, fills it from existing teacher assignments and quiz audiences, and adds the publishing function used by the updated app. Existing quiz and student records stay in place.
9. Apply [`009_teacher_class_catalog.sql`](../supabase/migrations/009_teacher_class_catalog.sql) after 008. It lets teachers open the subject catalog for their assigned classes and identify the subjects they teach in each one.
10. Copy the project URL and publishable client key from the Supabase project dashboard's Connect panel. In [supabase_config.dart](../lib/core/config/supabase_config.dart), paste them into `_savedUrl` and `_savedPublishableKey`. Save the file and run `flutter run -d chrome`. The development server uses `http://localhost:3000`. Keep the secret key, service-role key and database password private.
11. Deploy the [`admin-create-user` invitation function](../supabase/functions/admin-create-user/README.md) to enable **Approvals → Add account**. Configure the site's email redirect and an SMTP service suitable for your users. Verify that invitation recipients can open the link and set a password.
12. Verify the [delivery checks](USER_GUIDE.md#delivery-checks) with separate accounts in the configured project.

Email delivery, storage and hosted Supabase behavior require verification in your project. Expired quiz attempts are finalized as students reconnect. Configure and test rate limits in the deployed Auth/API environment before institutional use.

## Profile and dashboard access

If sign-in succeeds but `GET /rest/v1/profiles` returns `403` with `permission denied for table profiles`, review [the profile read repair](../supabase/repairs/restore_profile_read_access.sql). It restores authenticated profile reads with row-level security. On a partial installation without the app's normal profile policy, it allows active users to read their own profile.

Use [the read-only diagnostics](../supabase/repairs/account_and_data_diagnostics.sql) to identify other missing tables, functions, grants, or policies before repairing an existing database. If a student can sign in but has no assigned quizzes, enroll the student in a class and have its assigned teacher publish a quiz for that class.

If both quiz count cards show a load error but results and notifications appear, restart the student app with the updated Flutter code. The cards use the same Supabase function as the Quizzes page. The dashboard fix itself requires no new database function.

When all 19 app tables and the signup trigger exist but the app functions and data policies are missing, review [the partial-install repair](../supabase/repairs/complete_partial_install.sql). Run that file once as the database owner in SQL Editor. It checks the existing schema before adding the functions, application triggers, grants and policies inside one transaction. Rerun the diagnostics afterward and confirm all 49 checks report `OK`. Configure storage separately through `005_storage_policies.sql` if the app's storage buckets and policies have not been installed.
