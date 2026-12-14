import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/app_theme.dart';
import 'features/authentication/auth_screen.dart';
import 'features/authentication/pending_account_screen.dart';
import 'features/management/management_screens.dart';
import 'features/management/class_members_screen.dart';
import 'features/onboarding/onboarding_screens.dart';
import 'features/profile/profile_screen.dart';
import 'features/student/student_screens.dart';
import 'features/teacher/submissions_screen.dart';
import 'features/teacher/teacher_classes_screen.dart';

final themeModeProvider = NotifierProvider<ThemeController, ThemeMode>(
  ThemeController.new,
);

class ThemeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _load();
    return ThemeMode.system;
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    state = ThemeMode.values.byName(p.getString('theme') ?? 'system');
  }

  Future<void> set(ThemeMode value) async {
    state = value;
    final p = await SharedPreferences.getInstance();
    await p.setString('theme', value.name);
  }
}

class AuthRefresh extends ChangeNotifier {
  AuthRefresh({required this.invitation}) {
    subscription = Supabase.instance.client.auth.onAuthStateChange.listen((
      event,
    ) {
      if (event.event == AuthChangeEvent.passwordRecovery) recovery = true;
      if (event.event == AuthChangeEvent.signedOut) {
        recovery = false;
        invitation = false;
      }
      notifyListeners();
    }, onError: (Object _) => notifyListeners());
  }
  late final StreamSubscription<AuthState> subscription;
  bool recovery = false;
  bool invitation;

  void finishRecovery() {
    recovery = false;
    invitation = false;
    notifyListeners();
  }

  @override
  void dispose() {
    subscription.cancel();
    super.dispose();
  }
}

class QuizApp extends ConsumerStatefulWidget {
  const QuizApp({super.key, this.acceptedInvitation = false});

  final bool acceptedInvitation;
  @override
  ConsumerState<QuizApp> createState() => _QuizAppState();
}

class _QuizAppState extends ConsumerState<QuizApp> {
  late final AuthRefresh auth;
  late final GoRouter router;
  final client = Supabase.instance.client;
  @override
  void initState() {
    super.initState();
    auth = AuthRefresh(invitation: widget.acceptedInvitation);
    router = GoRouter(
      initialLocation: '/home',
      refreshListenable: auth,
      redirect: (context, state) {
        final loggedIn = client.auth.currentSession != null;
        if (!loggedIn) {
          return state.matchedLocation == '/login' ? null : '/login';
        }
        if (auth.recovery || auth.invitation) {
          return state.matchedLocation == '/reset' ? null : '/reset';
        }
        if (state.matchedLocation == '/login' ||
            state.matchedLocation == '/reset') {
          return '/home';
        }
        return null;
      },
      routes: [
        GoRoute(path: '/login', builder: (_, _) => const AuthScreen()),
        GoRoute(
          path: '/reset',
          builder: (_, _) => ResetPasswordScreen(
            invitation: auth.invitation,
            onComplete: auth.finishRecovery,
          ),
        ),
        GoRoute(path: '/home', builder: (_, _) => const AccountGate()),
      ],
    );
  }

  @override
  void dispose() {
    router.dispose();
    auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Quiz Management System',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.build(Brightness.light),
    darkTheme: AppTheme.build(Brightness.dark),
    themeMode: ref.watch(themeModeProvider),
    routerConfig: router,
  );
}

class AccountGate extends StatefulWidget {
  const AccountGate({super.key});
  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  late Future<Map<String, dynamic>?> profile;

  Future<Map<String, dynamic>?> load() async {
    final client = Supabase.instance.client;
    final userId = client.auth.currentUser?.id;
    if (userId == null) {
      throw AuthSessionMissingException();
    }

    return client
        .from('profiles')
        .select('id, email, full_name, role, status')
        .eq('id', userId)
        .maybeSingle();
  }

  @override
  void initState() {
    super.initState();
    profile = load();
  }

  void _retryProfile() {
    setState(() {
      profile = load();
    });
  }

  Widget accountMessage(String message, {bool canRetry = true}) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center),
                if (canRetry)
                  TextButton(
                    onPressed: _retryProfile,
                    child: const Text('Retry'),
                  ),
                TextButton(
                  onPressed: () => Supabase.instance.client.auth.signOut(),
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget handleProfileError(Object error) {
    final code = switch (error) {
      AuthException() => error.code ?? error.statusCode,
      PostgrestException() => error.code,
      _ => null,
    };
    if (error is AuthSessionMissingException ||
        const {
          '401',
          'PGRST301',
          'PGRST302',
          'PGRST303',
          'bad_jwt',
          'session_expired',
          'session_not_found',
        }.contains(code)) {
      return accountMessage(
        'Your session has ended. Sign out and sign in again.',
        canRetry: false,
      );
    }

    return switch (code) {
      '42501' || '42P17' => accountMessage(
        'The database blocked access to your profile. Ask an administrator '
        'to check profile permissions.',
      ),
      '42P01' ||
      '42703' ||
      'PGRST106' ||
      'PGRST204' ||
      'PGRST205' => accountMessage(
        'The database could not find the profile table or required fields. '
        'Ask an administrator to check the database setup.',
      ),
      _ => accountMessage(
        'Unable to load your account. Check your connection and try again.',
      ),
    };
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
    future: profile,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.error case final error?) {
        return handleProfileError(error);
      }
      final p = snapshot.data;
      if (p == null) {
        return accountMessage(
          'Your account profile is missing or unavailable. '
          'Ask an administrator to check your profile.',
        );
      }
      if (p['status'] == 'pending' || p['status'] == 'rejected') {
        return PendingAccountScreen(
          client: Supabase.instance.client,
          status: p['status'] as String,
          onCheckStatus: _retryProfile,
        );
      }
      if (p['status'] != 'active') {
        return accountMessage(
          'Your account is not active. Contact an administrator.',
        );
      }
      if (!const {'admin', 'teacher', 'student'}.contains(p['role'])) {
        return accountMessage(
          'Your profile has no valid role. Contact an administrator.',
        );
      }
      return HomeShell(
        key: ValueKey((p['id'], p['role'])),
        client: Supabase.instance.client,
        profile: p,
      );
    },
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.client, required this.profile});
  final SupabaseClient client;
  final Map<String, dynamic> profile;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _sectionHistory = <int>[];
  bool _drawerOpen = false;
  int selected = 0;
  String? updatedName;

  void _selectSection(int section) {
    if (section == selected) return;
    setState(() {
      _sectionHistory.add(selected);
      selected = section;
    });
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.profile['role'] as String;
    final sections = switch (role) {
      'admin' => [
        'Dashboard',
        'Users',
        'Approvals',
        'Subjects',
        'Classes',
        'Memberships',
        'Quizzes',
        'Profile',
      ],
      'teacher' => [
        'Dashboard',
        'My Classes',
        'Course Students',
        'My Quizzes',
        'Submissions',
        'Profile',
      ],
      _ => [
        'Dashboard',
        'My Classes',
        'Quizzes',
        'Results',
        'Notifications',
        'Profile',
      ],
    };
    final icons = <String, IconData>{
      'Dashboard': Icons.space_dashboard_outlined,
      'Users': Icons.people_outline,
      'Approvals': Icons.fact_check_outlined,
      'Subjects': Icons.menu_book_outlined,
      'Classes': Icons.groups_outlined,
      'Memberships': Icons.group_add_outlined,
      'My Classes': Icons.groups_outlined,
      'Course Students': Icons.groups_2_outlined,
      'Quizzes': Icons.quiz_outlined,
      'My Quizzes': Icons.quiz_outlined,
      'Submissions': Icons.assignment_turned_in_outlined,
      'Results': Icons.bar_chart,
      'Notifications': Icons.notifications_outlined,
      'Profile': Icons.person_outline,
    };
    final section = sections[selected];
    Widget body;
    if (section == 'Dashboard') {
      body = Dashboard(
        client: widget.client,
        profile: {
          ...widget.profile,
          if (updatedName != null) 'full_name': updatedName,
        },
        onOpenResults: role == 'student'
            ? () => _selectSection(sections.indexOf('Results'))
            : null,
      );
    } else if (section == 'Profile') {
      body = Consumer(
        builder: (context, ref, _) => ProfileScreen(
          client: widget.client,
          profile: {
            ...widget.profile,
            if (updatedName != null) 'full_name': updatedName,
          },
          themeMode: ref.watch(themeModeProvider),
          onNameChanged: (value) => setState(() => updatedName = value),
          onThemeChanged: (value) =>
              ref.read(themeModeProvider.notifier).set(value),
          onChangePassword: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (context) => ResetPasswordScreen(
                onComplete: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      );
    } else if (section == 'Approvals') {
      body = AccountApprovalsScreen(client: widget.client);
    } else if (section == 'Course Students') {
      body = TeacherRosterScreen(client: widget.client);
    } else if (role == 'teacher' && section == 'My Classes') {
      body = TeacherClassesScreen(
        client: widget.client,
        teacherId: widget.profile['id'] as String,
      );
    } else if (section == 'Memberships') {
      body = const ClassMembersScreen();
    } else if (section == 'Submissions') {
      body = const TeacherSubmissionsScreen();
    } else if (role == 'student') {
      body = switch (section) {
        'My Classes' => StudentClassesScreen(client: widget.client),
        'Quizzes' => StudentQuizzesScreen(client: widget.client),
        'Results' => const StudentResultsScreen(),
        _ => const StudentNotificationsScreen(),
      };
    } else {
      body = ManagementScreen(
        key: ValueKey(section),
        client: widget.client,
        section: section,
        role: role,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 800;
        final studentTabs = sections.where((name) => name != 'Profile');
        final destinations = [
          for (final name in sections)
            NavigationRailDestination(
              icon: Icon(icons[name]),
              label: Text(name),
            ),
        ];
        return PopScope<Object?>(
          canPop: _sectionHistory.isEmpty && (wide || !_drawerOpen),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (!wide && _drawerOpen) {
              _scaffold.currentState?.closeDrawer();
            } else if (_sectionHistory.isNotEmpty) {
              setState(() => selected = _sectionHistory.removeLast());
            }
          },
          child: Scaffold(
            key: _scaffold,
            onDrawerChanged: (open) => setState(() => _drawerOpen = open),
            appBar: AppBar(
              title: Text(section),
              actions: [
                if (!wide && role == 'student' && section != 'Profile')
                  IconButton(
                    onPressed: () =>
                        _selectSection(sections.indexOf('Profile')),
                    tooltip: 'Open profile',
                    icon: const Icon(Icons.person_outline),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Center(
                    child: Text(
                      role.toUpperCase(),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ),
              ],
            ),
            drawer: wide
                ? null
                : Drawer(
                    child: SafeArea(
                      child: ListView(
                        padding: EdgeInsets.zero,
                        children: [
                          const ListTile(
                            leading: Icon(Icons.school_rounded),
                            title: Text('Quiz Management System'),
                          ),
                          for (var i = 0; i < sections.length; i++)
                            ListTile(
                              leading: Icon(icons[sections[i]]),
                              title: Text(sections[i]),
                              selected: selected == i,
                              onTap: () {
                                _scaffold.currentState?.closeDrawer();
                                _selectSection(i);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
            bottomNavigationBar:
                !wide && role == 'student' && section != 'Profile'
                ? NavigationBar(
                    selectedIndex: selected,
                    onDestinationSelected: _selectSection,
                    destinations: [
                      for (final name in studentTabs)
                        NavigationDestination(
                          icon: Icon(icons[name]),
                          label: name,
                        ),
                    ],
                  )
                : null,
            body: Row(
              children: [
                if (wide)
                  NavigationRail(
                    extended: constraints.maxWidth >= 1100,
                    scrollable: true,
                    selectedIndex: selected,
                    onDestinationSelected: _selectSection,
                    destinations: destinations,
                  ),
                Expanded(
                  child: KeyedSubtree(
                    key: PageStorageKey(section),
                    child: body,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.client,
    required this.profile,
    this.onOpenResults,
  });
  final SupabaseClient client;
  final Map<String, dynamic> profile;
  final VoidCallback? onOpenResults;
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  late Map<String, Future<int> Function()> _loaders;
  late Map<String, Future<int>> _counts;
  Future<PostgrestResponse<PostgrestList>>? _publishedResults;

  Map<String, Future<int> Function()> _loadersForProfile() {
    final client = widget.client;
    final profileId = widget.profile['id'] as String;
    switch (widget.profile['role']) {
      case 'admin':
        return {
          'Users': () => client.from('profiles').count(),
          'Teachers': () =>
              client.from('profiles').count().eq('role', 'teacher'),
          'Students': () =>
              client.from('profiles').count().eq('role', 'student'),
          'Subjects': () => client.from('subjects').count(),
          'Classes': () => client.from('classes').count(),
          'Quizzes': () => client.from('quizzes').count(),
          'Published quizzes': () =>
              client.from('quizzes').count().eq('status', 'published'),
          'Draft quizzes': () =>
              client.from('quizzes').count().eq('status', 'draft'),
        };
      case 'teacher':
        return {
          'Assigned classes': () => client.from('classes').count(),
          'My quizzes': () =>
              client.from('quizzes').count().eq('teacher_id', profileId),
          'My published quizzes': () => client
              .from('quizzes')
              .count()
              .eq('teacher_id', profileId)
              .eq('status', 'published'),
          'My drafts': () => client
              .from('quizzes')
              .count()
              .eq('teacher_id', profileId)
              .eq('status', 'draft'),
        };
      default:
        return {
          'Published quizzes assigned to you': () async {
            final result = await client
                .rpc('available_quizzes')
                .select('id')
                .limit(1)
                .count();
            return result.count;
          },
          'Quiz windows open now': () async {
            // PostgreSQL resolves the timestamp literal using the server clock.
            final result = await client
                .rpc('available_quizzes')
                .lte('starts_at', 'now')
                .gt('closes_at', 'now')
                .select('id')
                .limit(1)
                .count();
            return result.count;
          },
          'Upcoming quizzes': () async {
            final result = await client
                .rpc('available_quizzes')
                .gt('starts_at', 'now')
                .select('id')
                .limit(1)
                .count();
            return result.count;
          },
          'Published results': _loadPublishedResultCount,
          'Pending results': () async {
            final result = await client
                .rpc('pending_results')
                .select('attempt_id')
                .limit(1)
                .count();
            return result.count;
          },
          'Unread notifications': () => client
              .from('notifications')
              .count()
              .eq('user_id', profileId)
              .isFilter('read_at', null),
        };
    }
  }

  void _loadProfileCounts() {
    _publishedResults = null;
    _loaders = _loadersForProfile();
    _counts = _loaders.map((label, load) => MapEntry(label, load()));
  }

  Future<int> _loadPublishedResultCount() async {
    final response = widget.client
        .rpc('published_results')
        .select('title,percentage,published_at')
        .order('published_at', ascending: false)
        .limit(5)
        .count();
    // Keep one Future for the count and recent scores. The function also
    // reconciles the student's expired attempts when it runs.
    final result = response.then((value) => value);
    _publishedResults = result;
    return (await result).count;
  }

  @override
  void initState() {
    super.initState();
    _loadProfileCounts();
  }

  @override
  void didUpdateWidget(covariant Dashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client != widget.client ||
        oldWidget.profile['id'] != widget.profile['id'] ||
        oldWidget.profile['role'] != widget.profile['role']) {
      _loadProfileCounts();
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              'Hello, ${widget.profile['full_name']}',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            onPressed: () => setState(_loadProfileCounts),
            tooltip: 'Refresh dashboard',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Your learning workspace at a glance.',
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      const SizedBox(height: 28),
      Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final entry in _counts.entries)
            SizedBox(
              key: ValueKey(entry.key),
              width: 210,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: FutureBuilder<int>(
                    future: entry.value,
                    builder: (context, snapshot) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.insights,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(entry.key),
                        const SizedBox(height: 8),
                        if (snapshot.connectionState != ConnectionState.done)
                          const LinearProgressIndicator()
                        else if (snapshot.hasError) ...[
                          const Text('Could not load this count.'),
                          TextButton(
                            onPressed: () => setState(() {
                              _counts[entry.key] = _loaders[entry.key]!();
                            }),
                            child: const Text('Retry'),
                          ),
                        ] else
                          Text(
                            '${snapshot.requireData}',
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      if (_publishedResults != null) ...[
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Recent results',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (widget.onOpenResults != null)
                      TextButton(
                        onPressed: widget.onOpenResults,
                        child: const Text('View results'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                FutureBuilder<PostgrestResponse<PostgrestList>>(
                  future: _publishedResults,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (snapshot.hasError) {
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Could not load recent results.'),
                        trailing: TextButton(
                          onPressed: () => setState(() {
                            _counts['Published results'] =
                                _loadPublishedResultCount();
                          }),
                          child: const Text('Retry'),
                        ),
                      );
                    }
                    final results = snapshot.requireData.data;
                    if (results.isEmpty) {
                      return const Text('Published scores will appear here.');
                    }
                    return Column(
                      children: [
                        for (final result in results)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(result['title'] as String),
                            subtitle: Text(
                              MaterialLocalizations.of(
                                context,
                              ).formatMediumDate(
                                DateTime.parse(result['published_at'] as String)
                                    .toLocal(),
                              ),
                            ),
                            trailing: Text(
                              '${(result['percentage'] as num).toStringAsFixed(1)}%',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );
}

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({
    super.key,
    required this.onComplete,
    this.invitation = false,
  });

  final VoidCallback onComplete;
  final bool invitation;
  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool saving = false;
  bool obscure = true;

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> _savePassword() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: password.text),
      );
      if (mounted) widget.onComplete();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Your password could not be saved. Try a different password or '
              'sign in again if your session has expired.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Password')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: AutofillGroup(
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.invitation
                        ? 'Finish setting up your account'
                        : 'Set a new password',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  if (widget.invitation)
                    const Text(
                      'Choose the password you’ll use to sign in next time.',
                    ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: password,
                    obscureText: obscure,
                    enabled: !saving,
                    autofillHints: const [AutofillHints.newPassword],
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: 'New password',
                      suffixIcon: IconButton(
                        tooltip: obscure ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => obscure = !obscure),
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) => (value ?? '').length < 8
                        ? 'Use at least 8 characters.'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: confirmation,
                    obscureText: obscure,
                    enabled: !saving,
                    autofillHints: const [AutofillHints.newPassword],
                    decoration: const InputDecoration(
                      labelText: 'Confirm new password',
                    ),
                    validator: (value) =>
                        value != password.text ? 'Passwords must match.' : null,
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: saving ? null : _savePassword,
                    child: Text(saving ? 'Saving…' : 'Save password'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
