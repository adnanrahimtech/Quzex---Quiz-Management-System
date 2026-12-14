import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/features/management/management_screens.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;
  late List<Map<String, dynamic>> questions;
  late List<Map<String, dynamic>> saves;
  late Map<String, dynamic> quiz;
  late List<Map<String, dynamic>> classLinks;
  late List<Map<String, dynamic>> publishCalls;
  late bool rejectPublication;

  setUp(() {
    questions = [
      {
        'id': 'old-question',
        'statement': 'Existing question',
        'type': 'short',
        'marks': 1,
        'position': 3,
      },
    ];
    saves = [];
    quiz = {
      'id': 'quiz-id',
      'title': 'Science quiz',
      'teacher_id': 'teacher-id',
      'subject_id': 'subject-id',
      'status': 'draft',
      'difficulty': 'medium',
      'duration_minutes': 30,
    };
    classLinks = [];
    publishCalls = [];
    rejectPublication = false;
    client = SupabaseClient(
      'https://supabase.example',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        http.Response response(Object? body, [int status = 200]) =>
            http.Response(
              body == null ? '' : jsonEncode(body),
              status,
              request: request,
              headers: {'content-type': 'application/json'},
            );
        final resource = request.url.pathSegments.last;
        switch ((request.method, resource)) {
          case ('GET', 'quizzes'):
            return response([quiz]);
          case ('GET', 'quiz_versions'):
            return response([
              {'id': 'version-id'},
            ]);
          case ('GET', 'questions'):
            return response(questions);
          case ('GET', 'teacher_assignments'):
            expect(request.url.queryParameters['teacher_id'], 'eq.teacher-id');
            final subjectFilter = request.url.queryParameters['subject_id'];
            final science = {
              'subjects': {
                'id': 'subject-id',
                'name': 'Science',
                'code': 'SCI',
              },
              'classes': {'id': 'class-id', 'name': 'Grade 9', 'section': 'A'},
            };
            if (subjectFilter != null) {
              expect(subjectFilter, 'eq.subject-id');
              return response([science]);
            }
            expect(request.url.queryParameters['subjects.active'], 'eq.true');
            return response([
              science,
              {
                'subjects': {
                  'id': 'other-subject',
                  'name': 'Math',
                  'code': 'MAT',
                },
                'classes': {
                  'id': 'other-class',
                  'name': 'Grade 10',
                  'section': 'B',
                },
              },
            ]);
          case ('GET', 'quiz_assignments'):
            expect(request.url.queryParameters['quiz_id'], 'eq.quiz-id');
            return response(classLinks);
          case ('POST', 'quiz_assignments'):
            classLinks.add(jsonDecode(request.body) as Map<String, dynamic>);
            return response(null, 201);
          case ('POST', 'publish_class_quiz'):
            final payload = jsonDecode(request.body) as Map<String, dynamic>;
            publishCalls.add(payload);
            if (rejectPublication) {
              return response({
                'code': 'P0001',
                'message': 'You are not assigned to teach this subject in every selected class.',
              }, 400);
            }
            quiz['status'] = 'published';
            quiz['subject_id'] = payload['p_subject_id'];
            classLinks = [
              for (final id in payload['p_class_ids'] as List<dynamic>)
                {'quiz_id': payload['p_quiz_id'], 'class_id': id},
            ];
            return response(null, 204);
          case ('POST', 'add_quiz_question'):
            final payload = jsonDecode(request.body) as Map<String, dynamic>;
            saves.add(payload);
            questions.add({
              'id': 'new-question',
              'statement': payload['p_statement'],
              'type': payload['p_type'],
              'marks': payload['p_marks'],
              'position': 4,
            });
            return response('new-question');
        }
        throw StateError('Unexpected request ${request.method} $resource');
      }),
    );
    addTearDown(client.dispose);
  });

  Future<void> openPublish(WidgetTester tester) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
  }

  Future<void> openQuizList(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManagementScreen(
            client: client,
            section: 'My Quizzes',
            role: 'teacher',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> selectSubject(WidgetTester tester, String label) async {
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('publishing allows only classes for the selected subject', (
    tester,
  ) async {
    await openQuizList(tester);
    await openPublish(tester);

    final publish = find.widgetWithText(FilledButton, 'Publish quiz');
    expect(find.text('Publish Science quiz'), findsOneWidget);
    expect(tester.widget<FilledButton>(publish).onPressed, isNull);
    expect(publishCalls, isEmpty);
    final scienceClass = find.widgetWithText(CheckboxListTile, 'Grade 9 A');
    final mathClass = find.widgetWithText(CheckboxListTile, 'Grade 10 B');
    expect(scienceClass, findsOneWidget);
    expect(mathClass, findsNothing);
    await tester.tap(scienceClass);
    await tester.pumpAndSettle();
    await selectSubject(tester, 'Math (MAT)');

    expect(scienceClass, findsNothing);
    expect(tester.widget<FilledButton>(publish).onPressed, isNull);
    await tester.tap(mathClass);
    await tester.pumpAndSettle();
    await selectSubject(tester, 'Science (SCI)');
    expect(tester.widget<CheckboxListTile>(scienceClass).value, isTrue);
    expect(mathClass, findsNothing);
    await selectSubject(tester, 'Math (MAT)');
    expect(tester.widget<CheckboxListTile>(mathClass).value, isTrue);
    expect(classLinks, isEmpty);
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(publishCalls, [
      {
        'p_quiz_id': 'quiz-id',
        'p_subject_id': 'other-subject',
        'p_class_ids': ['other-class'],
      },
    ]);
    expect(find.text('Quiz published'), findsOneWidget);
    expect(find.text('published • medium • 30 min'), findsOneWidget);
  });

  testWidgets(
    'publishing keeps saved class selections and shows server errors',
    (tester) async {
      classLinks.add({'quiz_id': 'quiz-id', 'class_id': 'class-id'});
      rejectPublication = true;

      await openQuizList(tester);
      await openPublish(tester);
      final checkbox = find.widgetWithText(CheckboxListTile, 'Grade 9 A');
      expect(tester.widget<CheckboxListTile>(checkbox).value, isTrue);
      await tester.tap(find.widgetWithText(FilledButton, 'Publish quiz'));
      await tester.pumpAndSettle();
      expect(publishCalls, hasLength(1));
      expect(find.text('Publish Science quiz'), findsOneWidget);
      expect(
        find.textContaining('not assigned to teach this subject'),
        findsOneWidget,
      );
      expect(tester.widget<CheckboxListTile>(checkbox).value, isTrue);
      expect(find.text('Quiz published'), findsNothing);
      expect(quiz['status'], 'draft');
    },
  );

  testWidgets('the add-question form closes cleanly and saves once', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: QuizEditor(client: client, quiz: quiz),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add question'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Single answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Short answer').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Question'),
      'What is the chemical symbol for oxygen?',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Accepted answer'),
      'O',
    );
    final save = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Add question'),
    );
    await tester.tap(save);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.text('What is the chemical symbol for oxygen?'),
      findsOneWidget,
    );
    expect(questions, hasLength(2));
    expect(saves, [
      {
        'p_version_id': 'version-id',
        'p_statement': 'What is the chemical symbol for oxygen?',
        'p_type': 'short',
        'p_marks': 1,
        'p_short_answer': 'O',
        'p_explanation': '',
        'p_options': [],
        'p_correct_options': [],
      },
    ]);
  });
}
