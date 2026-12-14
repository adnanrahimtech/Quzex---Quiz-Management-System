import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/features/management/class_members_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;
  late List<Map<String, dynamic>> links;
  late List<Map<String, dynamic>> assignments;

  setUp(() {
    links = [];
    assignments = [];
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

        switch ((request.method, request.url.pathSegments.last)) {
          case ('GET', 'class_students'):
            return response([]);
          case ('GET', 'teacher_assignments'):
            return response(assignments);
          case ('GET', 'class_subjects'):
            return response(links);
          case ('GET', 'profiles'):
            return response([
              {
                'id': 'teacher-id',
                'full_name': 'Taylor',
                'email': 'taylor@example.com',
                'role': 'teacher',
                'status': 'active',
              },
            ]);
          case ('GET', 'subjects'):
            return response([
              {
                'id': 'math-id',
                'name': 'Mathematics',
                'code': 'MATH',
                'active': true,
              },
              {
                'id': 'science-id',
                'name': 'Science',
                'code': 'SCI',
                'active': true,
              },
            ]);
          case ('POST', 'class_subjects'):
            links.add(jsonDecode(request.body) as Map<String, dynamic>);
            return response(null, 201);
          case ('POST', 'teacher_assignments'):
            final assignment = jsonDecode(request.body) as Map<String, dynamic>;
            assignments.add({'id': 'assignment-id', ...assignment});
            return response(null, 201);
          case ('DELETE', 'class_subjects'):
            expect(request.url.queryParameters, {
              'class_id': 'eq.class-id',
              'subject_id': 'eq.math-id',
            });
            return response({
              'code': '23503',
              'message': 'Still referenced',
            }, 409);
        }
        throw StateError('Unexpected request ${request.method} ${request.url}');
      }),
    );
    addTearDown(client.dispose);
  });

  testWidgets(
    'teachers can be assigned only to subjects attached to the class',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: ClassDetailScreen(
            client: client,
            classData: const {
              'id': 'class-id',
              'name': 'Grade 8',
              'section': 'A',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final assign = find.widgetWithText(FilledButton, 'Assign');
      expect(tester.widget<FilledButton>(assign).onPressed, isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Add subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mathematics (MATH)').hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to class'));
      await tester.pumpAndSettle();

      expect(links, [
        {'class_id': 'class-id', 'subject_id': 'math-id'},
      ]);
      expect(find.text('Mathematics'), findsOneWidget);
      await tester.ensureVisible(assign);
      await tester.tap(assign);
      await tester.pumpAndSettle();
      final fields = find.byType(DropdownButtonFormField<String>);
      await tester.tap(fields.at(0));
      await tester.pumpAndSettle();
      expect(find.text('Science (SCI)'), findsNothing);
      await tester.tap(find.text('Mathematics (MATH)').hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(fields.at(1));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Taylor · taylor@example.com').hitTestable().last,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: assign),
      );
      await tester.pumpAndSettle();

      expect(assignments, [
        {
          'id': 'assignment-id',
          'class_id': 'class-id',
          'subject_id': 'math-id',
          'teacher_id': 'teacher-id',
        },
      ]);
      expect(find.text('Taylor'), findsOneWidget);
      expect(tester.widget<FilledButton>(assign).onPressed, isNull);

      await tester.tap(find.byTooltip('Remove Mathematics from this class'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(
        find.text(
          'This subject is still linked to a teacher assignment or quiz in this class.',
        ),
        findsOneWidget,
      );
      expect(links, hasLength(1));
    },
  );
}
