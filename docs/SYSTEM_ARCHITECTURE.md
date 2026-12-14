# System architecture

## Components

```mermaid
flowchart LR
  U[Administrator, teacher or student] --> UI[Flutter Android or web interface]
  UI --> AUTH[Supabase Auth]
  UI --> API[Supabase PostgREST and RPC]
  UI --> STORE[Private Supabase Storage]
  API --> DB[(PostgreSQL)]
  AUTH --> DB
  DB --> RLS[Row-level security and role checks]
  DB --> RPC[Attempt, grading and publication functions]
```

The Flutter application initializes Supabase from the configured project URL and publishable key. GoRouter separates sign-in, password setup, and authenticated home. `AccountGate` sends pending or declined applicants to their status screen and opens the role-specific dashboard after approval. The database checks identity, active status, roles and ownership through grants, policies and RPCs.

The UI uses Riverpod for appearance preferences, Shared Preferences for persisting that choice, and Supabase Flutter for authentication and data access. The application source separates theme, authentication, management and student screens. Management screens query the tables their authenticated role is permitted to access. The dashboard counts the returned records. The current management search filters at most the first 100 loaded rows, rather than performing server-side pagination.

## Quiz flow

An administrator establishes profiles, subjects, classes, enrollments and teacher assignments through authorized administration. The teacher creates a draft and version, adds questions, keys and options, assigns classes, and invokes the publication RPC. The server locks published content against edits. `available_quizzes` returns quiz information permitted to the student; `start_quiz_attempt` checks eligibility, timing and attempt count and saves an ordered snapshot. The student reads the safe `get_attempt` projection, saves answers with `save_answer`, and calls `submit_attempt`. RPCs determine the server deadline, protect snapshots and calculate scores. Grading and result publication are server functions. `published_results` filters for authorized released results. The UI never needs an answer key during an active attempt.

Student timers use the server timestamp and expiry as the starting interval, then a local monotonic stopwatch to update the display. Network latency and operating-system suspension can affect the display; only the database determines whether an answer is accepted. A pending answer that has not reached the server is not durable. Submission and recovery require connectivity.

## Data and access

Supabase Auth owns authentication identities. `profiles` contains assigned roles and account status. `registration_requests` holds the role the applicant requested, and `class_enrollment_requests` tracks later class requests. The admin approval RPCs update access and enrollment in a transaction. The `admin-create-user` Edge Function verifies the caller before using Supabase Auth to send an invitation. `profile_details` keeps phone numbers and bios separate from the teacher roster. The roster RPC checks the exact assigned subject and class pair before returning active students.

Classes link students and teacher assignments. Quizzes link subjects, versions, questions, options and class assignments. Attempts contain ordered snapshots and answers, and results reference attempts. Notifications belong to users. Elevated functions verify authorization before returning records or changing data. Answer keys and attempt snapshots remain protected outside explicitly authorized result review.

Migrations and policies are source files, not proof of a deployed or audited system. Apply them in order to a suitable test project, run the database security tests and review the actual deployed grants before handling real student data. Do not put a service-role key in the client.

## Current boundaries

The teacher submissions screen reads permitted attempts and answers and invokes the grading and publication RPCs. For a published result, the student can export a PDF or request detailed review, subject to teacher permission. Full reporting and analytics, question bank management, offline synchronization and background notifications require further implementation. See the test report for completed checks and the setup guide for invitation deployment.

