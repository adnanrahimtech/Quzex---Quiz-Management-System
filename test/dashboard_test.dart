import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/app.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;
  late List<http.Request> quizRequests;
  late bool failOpenQuizzes;

  setUp(() {
    quizRequests = [];
    failOpenQuizzes = false;
    client = SupabaseClient(
      'https://supabase.example',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        var total = 0;
        var row = '{"id":"record"}';
        switch (request.url.path) {
          case '/rest/v1/rpc/available_quizzes':
            quizRequests.add(request);
            expect(request.method, 'POST');
            expect(request.url.queryParameters['select'], 'id');
            expect(request.url.queryParameters['limit'], '1');
            expect(request.headers['prefer'], contains('count=exact'));
            if (request.url.queryParameters['starts_at'] == 'lte.now') {
              expect(request.url.queryParameters['closes_at'], 'gt.now');
              if (failOpenQuizzes) {
                return http.Response(
                  '{"message":"Temporary failure","code":"PGRST_TEST"}',
                  400,
                  request: request,
                );
              }
              total = 1;
            } else if (request.url.queryParameters['starts_at'] == 'gt.now') {
              expect(request.url.queryParameters['closes_at'], isNull);
              total = 2;
            } else {
              expect(request.url.queryParameters['starts_at'], isNull);
              total = 3;
            }
          case '/rest/v1/rpc/published_results':
            total = 2;
            if (request.url.queryParameters['limit'] == '5') {
              expect(
                request.url.queryParameters['order'],
                'published_at.desc.nullslast',
              );
              row =
                  '{"title":"Biology check","percentage":87.5,'
                  '"published_at":"2026-12-01T10:00:00Z"}';
            }
          case '/rest/v1/rpc/pending_results':
            expect(request.url.queryParameters['select'], 'attempt_id');
          case '/rest/v1/notifications':
            expect(request.method, 'HEAD');
          default:
            fail('Unexpected request to ${request.url.path}');
        }
        return http.Response(
          request.method == 'HEAD'
              ? ''
              : total == 0
              ? '[]'
              : '[$row]',
          200,
          headers: {
            'content-type': 'application/json',
            'content-range': total == 0 ? '*/0' : '0-0/$total',
          },
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
  });

  testWidgets('student dashboard counts assigned and open quizzes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    failOpenQuizzes = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Dashboard(
            client: client,
            profile: const {
              'id': 'student-id',
              'role': 'student',
              'full_name': 'Test Student',
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder cardText(String label, String value) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Card)),
      matching: find.text(value),
    );

    const assigned = 'Published quizzes assigned to you';
    const open = 'Quiz windows open now';
    expect(cardText(assigned, '3'), findsOneWidget);
    expect(cardText('Upcoming quizzes', '2'), findsOneWidget);
    expect(cardText('Published results', '2'), findsOneWidget);
    expect(cardText('Pending results', '0'), findsOneWidget);
    expect(cardText('Unread notifications', '0'), findsOneWidget);
    expect(cardText('Recent results', 'Biology check'), findsOneWidget);
    expect(cardText('Recent results', '87.5%'), findsOneWidget);
    expect(cardText(open, 'Could not load this count.'), findsOneWidget);
    expect(quizRequests, hasLength(3));

    failOpenQuizzes = false;
    await tester.tap(cardText(open, 'Retry'));
    await tester.pumpAndSettle();
    expect(cardText(open, '1'), findsOneWidget);
    expect(find.text('Could not load this count.'), findsNothing);
    expect(quizRequests, hasLength(4));
  });
}
