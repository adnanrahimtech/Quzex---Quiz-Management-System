import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/features/management/management_screens.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<Map<String, dynamic>> subjects;
  late List<Map<String, dynamic>> classes;
  late SupabaseClient client;

  setUp(() {
    subjects = [];
    classes = [];
    client = SupabaseClient(
      'https://supabase.example',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final resource = request.url.pathSegments.last;
        Object? body;
        var status = 200;
        if (request.method == 'POST') {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          if (resource == 'classes') {
            final created = {'id': 'class-id', ...payload};
            classes.add(created);
            body = created;
          } else {
            expect(resource, 'subjects');
            subjects.add(payload);
          }
          status = 201;
        } else {
          expect(request.method, 'GET');
          body = switch (resource) {
            'subjects' => subjects,
            'classes' => classes,
            'class_students' || 'teacher_assignments' || 'profiles' => [],
            'class_subjects' => [],
            _ => throw StateError('Unexpected resource $resource'),
          };
        }
        return http.Response(
          body == null ? '' : jsonEncode(body),
          status,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
  });

  testWidgets('creating a class opens class subject management', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManagementScreen(
            client: client,
            section: 'Classes',
            role: 'admin',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add class'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Grade 9',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Section'), 'A');
    await tester.tap(find.text('Save and add subjects'));
    await tester.pumpAndSettle();

    expect(classes, [
      {'id': 'class-id', 'name': 'Grade 9', 'section': 'A'},
    ]);
    expect(find.text('Grade 9 · A'), findsOneWidget);
    expect(find.text('Class subjects'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grade 9'));
    await tester.pumpAndSettle();
    expect(find.text('Class subjects'), findsOneWidget);
  });

  testWidgets('adding a subject dismisses the form and refreshes the list', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManagementScreen(
            client: client,
            section: 'Subjects',
            role: 'admin',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching records found.'), findsOneWidget);

    final addSubject = find.text('Add subject');
    await tester.tap(addSubject);
    await tester.pumpAndSettle();
    final subjectFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(subjectFields.at(0), 'Biology');
    await tester.enterText(subjectFields.at(1), 'BIO-101');
    await tester.enterText(subjectFields.at(2), 'Introductory biology');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Saved successfully'), findsOneWidget);
    expect(subjects, [
      {
        'name': 'Biology',
        'code': 'BIO-101',
        'description': 'Introductory biology',
      },
    ]);

    await tester.tap(addSubject);
    await tester.pumpAndSettle();
    await tester.enterText(subjectFields.at(0), 'Cancelled subject');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Cancelled subject'), findsNothing);
    expect(subjects, hasLength(1));
  });
}
