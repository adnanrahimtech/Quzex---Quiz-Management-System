import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/features/student/student_screens.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;

  setUp(() {
    client = SupabaseClient(
      'https://supabase.example',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/rest/v1/class_students');
        expect(
          request.url.queryParameters['select'],
          'classes(id,name,section,class_subjects(subjects(id,name,code,description,active)))',
        );
        return http.Response(
          jsonEncode([
            {
              'classes': {
                'id': 'grade-9-a',
                'name': 'Grade 9',
                'section': 'A',
                'class_subjects': [
                  {
                    'subjects': {
                      'name': 'Mathematics',
                      'code': 'MATH',
                      'description': 'Algebra and geometry',
                      'active': true,
                    },
                  },
                  {
                    'subjects': {'name': 'Old science course', 'active': false},
                  },
                ],
              },
            },
            {
              'classes': {
                'id': 'grade-9-b',
                'name': 'Grade 9',
                'section': 'B',
                'class_subjects': [],
              },
            },
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
  });

  testWidgets('my classes shows active subjects grouped by enrollment', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StudentClassesScreen(client: client)),
      ),
    );
    await tester.pumpAndSettle();

    Finder textInClass(String label, String text) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Card)),
      matching: find.text(text),
    );

    expect(textInClass('Grade 9 · A', 'Mathematics'), findsOneWidget);
    expect(
      textInClass('Grade 9 · A', 'MATH · Algebra and geometry'),
      findsOneWidget,
    );
    expect(find.text('Old science course'), findsNothing);
    expect(
      textInClass(
        'Grade 9 · B',
        'No subjects have been added to this class yet.',
      ),
      findsOneWidget,
    );
  });
}
