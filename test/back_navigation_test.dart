import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quiz_management_system/app.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;
  late bool platformBackHandled;
  late List<String> teacherCatalogRequests;

  setUp(() {
    platformBackHandled = false;
    teacherCatalogRequests = [];
    client = SupabaseClient(
      'https://supabase.example',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final resource = request.url.pathSegments.last;
        final filters = request.url.queryParameters;
        final Object body;
        if (resource == 'list_teacher_class_subjects') {
          expect(request.method, 'POST');
          final params = jsonDecode(request.body) as Map<String, dynamic>;
          final classId = params['p_class_id'] as String;
          expect(params, {'p_class_id': classId});
          teacherCatalogRequests.add(classId);
          body = [
            {
              'subject_id': 'math',
              'subject_name': 'Mathematics',
              'subject_code': 'MATH',
              'active': true,
              'assigned_to_me': classId == 'class-id',
            },
            {
              'subject_id': 'history',
              'subject_name': 'History',
              'subject_code': 'HIST',
              'active': true,
              'assigned_to_me': classId == 'class-b',
            },
          ];
        } else {
          final isTeacherList =
              filters['select'] ==
              'id,name,section,teacher_assignments!inner()';
          if (isTeacherList) {
            expect(filters['teacher_assignments.teacher_id'], 'eq.user-id');
          }
          body = switch (resource) {
            'classes' => [
              {'id': 'class-id', 'name': 'Grade 9', 'section': 'A'},
              if (isTeacherList)
                {'id': 'class-b', 'name': 'Grade 9', 'section': 'B'},
            ],
            'profile_details' => {'phone': '', 'bio': ''},
            _ => [],
          };
        }
        return http.Response(
          request.method == 'HEAD' ? '' : jsonEncode(body),
          200,
          request: request,
          headers: {'content-type': 'application/json', 'content-range': '*/0'},
        );
      }),
    );
    addTearDown(client.dispose);
  });

  Future<GoRouter> openApp(WidgetTester tester, String role) async {
    await tester.binding.setSurfaceSize(const Size(400, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => HomeShell(
            client: client,
            profile: {'id': 'user-id', 'role': role, 'full_name': 'Test User'},
          ),
        ),
        GoRoute(
          path: '/login',
          builder: (_, _) => const Scaffold(body: Text('Sign in')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
          onNavigationNotification: (notification) {
            platformBackHandled = notification.canHandlePop;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> backGesture(WidgetTester tester, {required bool commit}) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const start = MethodCall('startBackGesture', {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    final finish = MethodCall(
      commit ? 'commitBackGesture' : 'cancelBackGesture',
    );
    for (final message in [start, finish]) {
      await messenger.handlePlatformMessage(
        'flutter/backgesture',
        const StandardMethodCodec().encodeMethodCall(message),
        (_) {},
      );
    }
    await tester.pumpAndSettle();
  }

  Finder title(String text) => find.widgetWithText(AppBar, text);

  Future<void> chooseFromMenu(WidgetTester tester, String section) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, section));
    await tester.pumpAndSettle();
  }

  testWidgets('Back closes drawer and details before returning through tabs', (
    tester,
  ) async {
    final router = await openApp(tester, 'admin');
    expect(platformBackHandled, isFalse);
    await chooseFromMenu(tester, 'Subjects');
    expect(title('Subjects'), findsOneWidget);
    expect(platformBackHandled, isTrue);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    await back(tester);
    expect(find.byType(Drawer), findsNothing);
    expect(title('Subjects'), findsOneWidget);

    await chooseFromMenu(tester, 'Classes');
    await tester.tap(find.text('Grade 9'));
    await tester.pumpAndSettle();
    expect(title('Grade 9 · A'), findsOneWidget);
    await back(tester);
    expect(title('Classes'), findsOneWidget);
    await back(tester);
    expect(title('Subjects'), findsOneWidget);
    await backGesture(tester, commit: false);
    expect(title('Subjects'), findsOneWidget);
    await backGesture(tester, commit: true);
    expect(title('Dashboard'), findsOneWidget);
    expect(platformBackHandled, isFalse);
    expect(await router.routerDelegate.popRoute(), isFalse);
  });

  testWidgets('teacher class pages mark assignments for the open class', (
    tester,
  ) async {
    await openApp(tester, 'teacher');
    await chooseFromMenu(tester, 'My Classes');
    expect(title('My Classes'), findsOneWidget);

    Finder assignment(String subject) => find.descendant(
      of: find.widgetWithText(ListTile, subject),
      matching: find.text('Assigned to you'),
    );

    await tester.tap(find.text('Section A'));
    await tester.pumpAndSettle();
    expect(title('Grade 9 · A'), findsOneWidget);
    expect(assignment('Mathematics'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(assignment('History'), findsNothing);
    await back(tester);
    expect(title('My Classes'), findsOneWidget);

    await tester.tap(find.text('Section B'));
    await tester.pumpAndSettle();
    expect(title('Grade 9 · B'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
    expect(assignment('Mathematics'), findsNothing);
    expect(assignment('History'), findsOneWidget);
    expect(teacherCatalogRequests, ['class-id', 'class-b']);
  });

  testWidgets('student Back returns from a shortcut through the visited tabs', (
    tester,
  ) async {
    final router = await openApp(tester, 'student');
    await tester.tap(find.widgetWithText(NavigationDestination, 'My Classes'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Quizzes'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Quizzes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open profile'));
    await tester.pumpAndSettle();
    expect(title('Profile'), findsOneWidget);

    await back(tester);
    expect(title('Quizzes'), findsOneWidget);
    await back(tester);
    expect(title('My Classes'), findsOneWidget);

    router.go('/login');
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(await router.routerDelegate.popRoute(), isFalse);
  });
}
