import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/main.dart';
import 'package:quiz_management_system/features/authentication/auth_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('missing configuration is explained', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ConfigurationScreen()));
    expect(find.text('Connect your workspace'), findsOneWidget);
    expect(
      find.textContaining('lib/core/config/supabase_config.dart'),
      findsOneWidget,
    );
  });
  testWidgets(
    'registration offers Student and Teacher requests and validates input',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: AuthScreen()));
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(find.text('Requested role'), findsOneWidget);
      await tester.tap(find.text('Requested role'));
      await tester.pumpAndSettle();
      expect(find.text('Student'), findsOneWidget);
      expect(find.text('Teacher'), findsOneWidget);
      expect(find.text('Administrator'), findsNothing);
      await tester.tap(find.text('Teacher'));
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(FilledButton, 'Request account');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Teacher'), findsOneWidget);
      expect(find.text('Enter your name.'), findsOneWidget);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
    },
  );

  testWidgets('system Back returns from registration to sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AuthScreen()));

    final email = find.widgetWithText(TextFormField, 'Email address');
    await tester.enterText(email, 'student@example.com');
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Request an account'), findsOneWidget);

    await tester.tap(find.text('Requested role'));
    await tester.pumpAndSettle();
    expect(find.text('Teacher'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Teacher'), findsNothing);
    expect(find.text('Request an account'), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('student@example.com'), findsOneWidget);

    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    final signIn = find.text('Already have an account? Sign in');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(email))?.popDisposition,
      RoutePopDisposition.bubble,
    );
  });

  group('sign-in', () {
    late SupabaseClient client;
    late List<Map<String, dynamic>> signIns;

    setUp(() {
      signIns = [];
      client = SupabaseClient(
        'https://supabase.example',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.url.path, '/auth/v1/token');
          signIns.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            '{"message":"Invalid login credentials","code":"invalid_credentials"}',
            400,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
    });

    testWidgets('checks an existing password with Supabase Auth', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: AuthScreen(client: client)));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'legacy@example.com');
      await tester.enterText(fields.at(1), 'oldpwd');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();

      expect(signIns, [containsPair('password', 'oldpwd')]);
      expect(find.text('Invalid login credentials'), findsOneWidget);
      expect(find.text('Use at least 8 characters.'), findsNothing);
    });
  });
}
