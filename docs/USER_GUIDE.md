# User guide

This guide describes the screens included in this project. A configured Supabase project, an active account and an internet connection are required. An administrator must set up classes, assignments and accounts before a complete quiz workflow can be tested. There is no offline demo or background push service.

## Back on Android

Use the phone’s Back button or gesture to close a dialog or menu, return from a detail screen, or revisit the previous section. Once you reach the first screen with no history, Android can leave the app. Pressing Back from account registration returns to sign-in and keeps your email address.

Leaving a live quiz saves pending answers before returning to its instructions. If saving fails, stay on the quiz and retry after reconnecting. The quiz timer continues running while you are away.

## Sign in or register

All roles use the same sign-in screen. Select **Create an account**, choose **Student** or **Teacher**, and verify your email. Then sign in and use **Check status** while an administrator reviews your request. Students can choose a class from the pending screen. **Administrator** access is provisioned by the institution.

Use **Forgot password?** to request a reset. After approval, **Profile** lets you edit your name, phone number and bio, review approved classes or course assignments, and change your password or appearance. Students can request another class from **Profile → Class requests**. An administrator reviews it and any existing enrollments stay in place.

## Administrator

Open the navigation drawer on a narrow screen or use the sidebar on a wide screen. The dashboard displays counts returned for your account. **Users** lists profiles and lets an administrator change account status and roles. **Subjects** and **Classes** support adding, editing and deleting records, subject to database restrictions. **Quizzes** lists accessible quizzes. Search applies to the records currently loaded; the management list is limited to 100 records.

Use **Approvals** to review Student and Teacher requests and separate class enrollment requests. Choose **Add account** to invite a Student or Teacher by email. See the database setup instructions for enabling invitations.

In **Subjects**, create the subjects your school offers. Then go to **Classes → Add class → Save and add subjects**. Use **Class subjects** to add catalog entries to that class. For an existing class, click its row or open **⋮ → Manage class**. Enroll students and assign an active teacher to a class subject from the same page. **Memberships** also opens these class details. A class subject can appear to students before a teacher is assigned. Existing teacher assignments and quiz audiences protect their class subject entries from deletion.

## Teacher

Open **My Classes** and tap a class to see its full subject list. **Assigned to you** marks the subjects you teach in that class. Inactive subjects are labeled separately.

Use **Course Students** to select one of your assigned class and subject combinations and view its roster. In **My Quizzes**, create a draft, enter its details, then use its menu to open **Questions and classes**. The editor supports single choice, multiple choice, true/false, short-answer and descriptive questions. A published version cannot be edited as a draft.

Choose **Publish** from the quiz menu. Confirm the subject and select one or more classes that you teach for it. You can change the subject in this dialog and choose a new audience. If you have no eligible classes for the subject, ask an administrator to add your assignment from the class details.

Publishing and editing depend on valid server-side permissions and assigned data. The draft form accepts local start, closing and optional result-release times. The current interface does not provide a full question bank or CSV import. Open **Submissions** to review submitted answers, assign marks and feedback to short or descriptive answers, and publish a fully graded result. Published or scheduled results cannot be changed there. Do not assume a descriptive response has been evaluated until an authorized teacher grades it and the result is published.

## Student

Open **My Classes** to see the subjects offered by each class you are enrolled in. Students see an active subject as soon as an administrator adds it to their class.

1. On **Dashboard**, check the counts for published assignments, open quiz windows, upcoming quizzes and results. Use the refresh button after a teacher publishes a quiz. Open **Quizzes** to read a quiz’s description and instructions.
2. Select **Start or resume quiz**. The server checks class membership, the availability window and attempt limit. A previously started attempt can be resumed while it is eligible.
3. Select or type an answer. Answers and review marks are sent to the server automatically; an error message offers a retry if saving fails. Use the numbered buttons to move between questions. Tap **Review** to mark a question and **Clear answer** to remove a response.
4. Submit from the final question and confirm. The countdown is based on the server-provided expiry and is a display aid; the server enforces the actual deadline. If the app is offline, unsaved answers cannot be submitted and may be lost. Reopen the quiz when connected to recover answers that were successfully saved.
5. Open **Results** for published scores and pending evaluation or publication status. Scores appear after grading and the release time. Open a published result to export a PDF or request answer review. Review is available when enabled by the teacher and the quiz and its active attempts have ended. Tap an unread notification to mark it read. Pull down on lists to refresh.

The result list does not yet offer subject filters or performance charts. Notification delivery is in-app only; deadline reminders and push notifications are not configured.

## Troubleshooting

- **Account cannot load:** verify connectivity, email confirmation and that the profile is active. Ask an administrator to check access.
- **Quiz is missing:** check the enrollment and class assignment, the publication state, and the quiz availability window with your teacher.
- **Cannot start or save:** the server may have reached the deadline or attempt limit; verify your connection and the message shown. The device clock does not grant extra time.
- **No result:** the teacher may still need to grade or publish it.
- **Reset link does not return to the app:** check the Supabase redirect configuration and platform deep-link setup described in the setup guide.

## Delivery checks

Use separate test accounts and a disposable class, subject and quiz.

1. **Administrator** — approve one Student and one Teacher. Create a class, add a subject to it and enroll the student. Verify the subject appears in the student's **My Classes** before assigning a teacher. Assign the teacher to that subject in the class, then check that a second student outside the class remains outside the teacher’s roster. Invite a separate account and verify the link and password setup.
2. **Teacher** — create a draft, save a choice question and a descriptive question, and select the subject and class when publishing. Check that the quiz appears to the enrolled student and stays unavailable to the other student.
3. **Student** — check the dashboard counts, open the quiz, answer one question, leave and resume. Confirm the saved answer appears. Complete one attempt manually and let another short test attempt expire.
4. **Teacher** — grade the descriptive response and release the result. If you scheduled the release, verify that the score and notification appear only after that time.
5. **Student** — open the released score, export its PDF, and confirm that answer review follows the teacher’s setting and quiz deadline. Mark the notification as read and refresh the dashboard.


