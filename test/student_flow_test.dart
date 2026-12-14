import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/features/student/student_screens.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;
  late Duration attemptDuration;
  late List<String> updates;
  late List<Object?> savedAnswers;
  Completer<void>? saveResponse;
  Completer<void>? submitResponse;
  late bool failFirstSave;
  late bool failFirstSubmission;

  setUp(() {
    attemptDuration = const Duration(minutes: 10);
    updates = [];
    savedAnswers = [];
    saveResponse = null;
    submitResponse = null;
    failFirstSave = false;
    failFirstSubmission = false;
    client = SupabaseClient(
      'https://supabase.example',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final rpc = request.url.pathSegments.last;
        final serverTime = DateTime.utc(2030, 1, 1);
        http.Response reply(Object? data, [int status = 200]) => http.Response(
          jsonEncode(data),
          status,
          request: request,
          headers: {'content-type': 'application/json'},
        );
        switch (rpc) {
          case 'available_quizzes':
            final now = DateTime.now().toUtc();
            return reply([
              {
                'id': 'quiz-1',
                'title': 'Biology',
                'duration_minutes': 10,
                'subject_name': 'Natural Sciences',
                'difficulty': 'easy',
                'starts_at': now
                    .subtract(const Duration(days: 1))
                    .toIso8601String(),
                'closes_at': now.add(const Duration(days: 1)).toIso8601String(),
              },
              {
                'id': 'quiz-2',
                'title': 'Linear equations',
                'duration_minutes': 20,
                'subject_name': 'Mathematics',
                'difficulty': 'medium',
                'starts_at': now.add(const Duration(days: 1)).toIso8601String(),
                'closes_at': now.add(const Duration(days: 2)).toIso8601String(),
              },
            ]);
          case 'start_quiz_attempt':
            return reply('attempt-1');
          case 'get_attempt':
            return reply({
              'status': 'in_progress',
              'title': 'Biology',
              'server_time': serverTime.toIso8601String(),
              'expires_at': serverTime.add(attemptDuration).toIso8601String(),
              'questions': [
                {
                  'id': 'question-1',
                  'type': 'short',
                  'statement': 'Name the green pigment in plants.',
                },
              ],
            });
          case 'save_answer':
            updates.add(rpc);
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            savedAnswers.add(body['p_answer']);
            if (failFirstSave) {
              failFirstSave = false;
              return reply({'message': 'Saving unavailable.'}, 400);
            }
            await saveResponse?.future;
            return http.Response('', 204, request: request);
          case 'submit_attempt':
            updates.add(rpc);
            if (failFirstSubmission) {
              failFirstSubmission = false;
              return reply({
                'message': 'Submission unavailable. Try again.',
              }, 400);
            }
            await submitResponse?.future;
            return reply('result-1');
        }
        throw StateError('Unexpected request: ${request.url.path}');
      }),
    );
    addTearDown(client.dispose);
  });

  Future<void> openQuizzes(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StudentQuizzesScreen(client: client)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openAttempt(WidgetTester tester) async {
    await openQuizzes(tester);
    await tester.tap(find.text('Biology'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start or resume quiz'));
    await tester.pumpAndSettle();
    expect(find.text('Name the green pigment in plants.'), findsOneWidget);
  }

  testWidgets('quiz browse combines subject, difficulty and window filters', (
    tester,
  ) async {
    await openQuizzes(tester);

    Future<void> select(int field, String option) async {
      final dropdown = find.byType(DropdownButton<String>).at(field);
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).hitTestable().last);
      await tester.pumpAndSettle();
    }

    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Linear equations'), findsOneWidget);
    await select(0, 'Mathematics');
    expect(find.text('Biology'), findsNothing);
    expect(find.text('Linear equations'), findsOneWidget);
    await select(1, 'easy');
    expect(find.text('Linear equations'), findsNothing);
    await select(1, 'All levels');
    await select(2, 'Upcoming');
    expect(find.text('Linear equations'), findsOneWidget);
    await select(2, 'Open now');
    expect(
      find.text('No quizzes match your search or filters.'),
      findsOneWidget,
    );
  });

  testWidgets('system Back saves the answer and returns to quiz details', (
    tester,
  ) async {
    await openAttempt(tester);
    saveResponse = Completer<void>();
    await tester.enterText(find.byType(TextFormField), 'Chlorophyll');
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(savedAnswers, ['Chlorophyll']);
    expect(find.text('Quiz details'), findsNothing);

    saveResponse!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Quiz details'), findsOneWidget);
    expect(find.text('Start or resume quiz'), findsOneWidget);
    expect(updates, ['save_answer']);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Your quizzes'), findsOneWidget);
  });

  testWidgets('Back keeps the quiz open when the latest answer fails to save', (
    tester,
  ) async {
    await openAttempt(tester);
    failFirstSave = true;
    await tester.enterText(find.byType(TextFormField), 'Chlorophyll');
    await tester.pump();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Quiz details'), findsNothing);
    expect(find.text('Chlorophyll'), findsOneWidget);
    expect(find.text('Answer not saved: Saving unavailable.'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Quiz details'), findsOneWidget);
    expect(updates, ['save_answer', 'save_answer']);
    expect(savedAnswers, ['Chlorophyll', 'Chlorophyll']);
  });

  testWidgets('submission saves the latest answer and locks the form', (
    tester,
  ) async {
    submitResponse = Completer<void>();
    await openAttempt(tester);
    final field = find.byType(TextFormField);
    await tester.enterText(field, 'Chlorophyll');
    await tester.tap(find.text('Submit quiz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(updates, ['save_answer', 'submit_attempt']);
    expect(savedAnswers, ['Chlorophyll']);
    expect(tester.widget<TextFormField>(field).enabled, isFalse);

    submitResponse!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Your quizzes'), findsOneWidget);
    expect(find.text('Your attempt was submitted.'), findsOneWidget);
  });

  testWidgets(
    'the deadline dismisses confirmation and allows a failed submission to retry',
    (tester) async {
      attemptDuration = const Duration(seconds: 3);
      failFirstSubmission = true;
      await openAttempt(tester);
      await tester.tap(find.text('Submit quiz'));
      await tester.pumpAndSettle();
      expect(find.text('Submit quiz?'), findsOneWidget);

      // The attempt uses a monotonic stopwatch, independent of widget test pumps.
      await tester.runAsync(() => Future<void>.delayed(attemptDuration));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Submit quiz?'), findsNothing);
      expect(find.text('Submission unavailable. Try again.'), findsOneWidget);
      expect(updates, ['submit_attempt']);
      final expiredSubmit = find.text('Submit expired attempt');
      expect(expiredSubmit, findsOneWidget);
      await tester.tap(expiredSubmit);
      await tester.pumpAndSettle();
      expect(updates, ['submit_attempt', 'submit_attempt']);
      expect(find.text('Your quizzes'), findsOneWidget);
    },
  );
}
