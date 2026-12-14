import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TeacherClassesScreen extends StatefulWidget {
  const TeacherClassesScreen({
    super.key,
    required this.client,
    required this.teacherId,
  });

  final SupabaseClient client;
  final String teacherId;

  @override
  State<TeacherClassesScreen> createState() => _TeacherClassesScreenState();
}

class _TeacherClassesScreenState extends State<TeacherClassesScreen> {
  late Future<PostgrestList> _classes = _load();

  Future<PostgrestList> _load() async => await widget.client
      .from('classes')
      .select('id,name,section,teacher_assignments!inner()')
      .eq('teacher_assignments.teacher_id', widget.teacherId)
      .order('name')
      .order('section');

  Future<void> _refresh() async {
    setState(() {
      _classes = _load();
    });
    try {
      await _classes;
    } catch (_) {
      // The class list displays the failure and offers a retry.
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PostgrestList>(
    future: _classes,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return _LoadError(
          message: 'Could not load your classes.',
          retry: _refresh,
        );
      }
      final classes = snapshot.requireData;
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          itemCount: classes.isEmpty ? 1 : classes.length,
          itemBuilder: (context, index) {
            if (classes.isEmpty) {
              return const Text('You have no class assignments yet.');
            }
            final schoolClass = classes[index];
            final name = schoolClass['name'] as String;
            final section = (schoolClass['section'] as String? ?? '').trim();
            return Card(
              child: ListTile(
                leading: const Icon(Icons.groups_outlined),
                title: Text(name),
                subtitle: section.isEmpty ? null : Text('Section $section'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _TeacherClassSubjectsScreen(
                      client: widget.client,
                      classId: schoolClass['id'] as String,
                      title: section.isEmpty ? name : '$name · $section',
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    },
  );
}

class _TeacherClassSubjectsScreen extends StatefulWidget {
  const _TeacherClassSubjectsScreen({
    required this.client,
    required this.classId,
    required this.title,
  });

  final SupabaseClient client;
  final String classId;
  final String title;

  @override
  State<_TeacherClassSubjectsScreen> createState() =>
      _TeacherClassSubjectsScreenState();
}

class _TeacherClassSubjectsScreenState
    extends State<_TeacherClassSubjectsScreen> {
  late Future<PostgrestList> _subjects = _load();

  Future<PostgrestList> _load() => widget.client.rpc<PostgrestList>(
    'list_teacher_class_subjects',
    params: {'p_class_id': widget.classId},
  );

  void _refresh() {
    setState(() {
      _subjects = _load();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh subjects',
        ),
      ],
    ),
    body: FutureBuilder<PostgrestList>(
      future: _subjects,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _LoadError(
            message: switch (snapshot.error) {
              PostgrestException(code: '42501') =>
                'This class is no longer available to your account.',
              PostgrestException(code: 'PGRST202') => 'Class subjects are unavailable. Ask your administrator to apply database migration 009.',
              _ => 'Could not load subjects for this class.',
            },
            retry: _refresh,
          );
        }
        final subjects = snapshot.requireData;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Class subjects',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            if (subjects.isEmpty) const Text('This class has no subjects yet.'),
            for (final subject in subjects)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(subject['subject_name'] as String),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(subject['subject_code'] as String),
                      if (subject['assigned_to_me'] == true ||
                          subject['active'] == false)
                        Wrap(
                          spacing: 8,
                          children: [
                            if (subject['assigned_to_me'] == true)
                              const Chip(
                                avatar: Icon(Icons.check, size: 16),
                                label: Text('Assigned to you'),
                              ),
                            if (subject['active'] == false)
                              const Chip(label: Text('Inactive')),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.retry});

  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          TextButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
