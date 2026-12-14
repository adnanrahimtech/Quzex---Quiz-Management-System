# Database schema

The PostgreSQL schema uses UUID identifiers, `timestamptz` for instants, and numeric marks. `auth.users` remains the source of authentication identities. After migration 006, a new signup creates a pending application profile and a Student or Teacher registration request. Database foreign keys restrict deletion of academic history. Administrators can suspend accounts to retain that history.

```mermaid
erDiagram
  AUTH_USERS ||--|| PROFILES : has
  PROFILES ||--o| REGISTRATION_REQUESTS : requests
  PROFILES ||--o{ CLASS_ENROLLMENT_REQUESTS : requests
  CLASSES ||--o{ CLASS_ENROLLMENT_REQUESTS : receives
  PROFILES ||--o| PROFILE_DETAILS : owns
  PROFILES ||--o{ CLASS_STUDENTS : enrolls
  CLASSES ||--o{ CLASS_STUDENTS : contains
  CLASSES ||--o{ CLASS_SUBJECTS : offers
  SUBJECTS ||--o{ CLASS_SUBJECTS : listed
  CLASS_SUBJECTS ||--o{ TEACHER_ASSIGNMENTS : staffed
  CLASS_SUBJECTS ||--o{ QUIZ_ASSIGNMENTS : receives
  PROFILES ||--o{ TEACHER_ASSIGNMENTS : teaches
  CLASSES ||--o{ TEACHER_ASSIGNMENTS : assigned
  SUBJECTS ||--o{ TEACHER_ASSIGNMENTS : covers
  PROFILES ||--o{ QUIZZES : owns
  SUBJECTS ||--o{ QUIZZES : groups
  QUIZZES ||--o{ QUIZ_ASSIGNMENTS : assigns
  CLASSES ||--o{ QUIZ_ASSIGNMENTS : receives
  QUIZZES ||--o{ QUIZ_VERSIONS : versions
  QUIZ_VERSIONS ||--o{ QUESTIONS : contains
  QUESTIONS ||--o{ QUESTION_OPTIONS : offers
  QUESTIONS ||--|| ANSWER_KEYS : protects
  PROFILES ||--o{ QUESTION_BANK : owns
  QUIZZES ||--o{ QUIZ_ATTEMPTS : attempted
  PROFILES ||--o{ QUIZ_ATTEMPTS : takes
  QUIZ_VERSIONS ||--o{ QUIZ_ATTEMPTS : uses
  QUIZ_ATTEMPTS ||--o{ ATTEMPT_QUESTIONS : snapshots
  QUIZ_ATTEMPTS ||--o{ STUDENT_ANSWERS : records
  QUIZ_ATTEMPTS ||--o| QUIZ_RESULTS : produces
  PROFILES ||--o{ NOTIFICATIONS : receives
  PROFILES ||--o{ ANNOUNCEMENTS : authors
  PROFILES ||--o{ AUDIT_LOGS : acts
```

`class_subjects` records the subjects offered by each class. `class_students` records student enrollments and `teacher_assignments` assigns teachers to specific class subjects. A quiz belongs to a teacher and subject, and `quiz_assignments` links it to class subjects. A draft version owns questions, options and protected answer keys. `publish_class_quiz` validates the selected subject and class audience against teacher assignments and publishes in the same transaction. Publishing freezes the version after checking its questions and answer keys. Create another quiz when changing published content.

An attempt snapshots question text, marks, answer keys, and a fixed option order in `attempt_questions`. This table is private to the owning teacher and administrators. `get_attempt` returns a safe projection to the student. `student_answers` stores answers and grading, but is not directly readable by students. A unique result per attempt, a row lock, and a unique open-attempt index prevent duplicate submissions and concurrent attempt creation. Attempts copy total marks and pass threshold when started. Quiz timestamps and limits are checked by the server.

`available_quizzes`, `start_quiz_attempt`, `get_attempt`, `save_answer`, `submit_attempt`, `pending_results`, `published_results` and `review_result` are the student RPC interface. Choice answers use a JSON array of selected option UUID strings; short and descriptive answers use JSON strings. Short answers compare case-insensitively after trimming and collapsing whitespace. Multiple-answer scoring is all-or-nothing. Unanswered questions receive zero; answered descriptive questions require manual grading. `grade_answer` and `publish_result` support teacher grading and release. `review_result` releases keys and explanations only when review is enabled and results are released.

`notifications` holds per-user messages. Quiz publication notifies enrolled students, and manual result publication creates a result notification. `announcements` stores global or class messages. `audit_logs` records role and status changes, registration decisions, and class enrollment decisions.

The migrations have not been executed in a Supabase environment. See [DATABASE_SETUP.md](DATABASE_SETUP.md) for setup and outstanding verification.
