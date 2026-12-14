import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Administrator class subjects, enrollment, and teacher assignments.
/// Database RLS remains the authority for all reads and writes.
class ClassMembersScreen extends StatefulWidget {
  const ClassMembersScreen({super.key});

  @override
  State<ClassMembersScreen> createState() => _ClassMembersScreenState();
}

class _ClassMembersScreenState extends State<ClassMembersScreen> {
  final client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> future;

  @override
  void initState() {
    super.initState();
    reload();
  }

  void reload() {
    future = load();
  }

  Future<List<Map<String, dynamic>>> load() async =>
      List<Map<String, dynamic>>.from(
        await client.from('classes').select('id,name,section').order('name'),
      );

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _ErrorView(
          error: snapshot.error!,
          retry: () => setState(reload),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final classes = snapshot.data!;
      return RefreshIndicator(
        onRefresh: () async {
          setState(reload);
          try {
            await future;
          } catch (_) {
            // The FutureBuilder shows the error and offers a retry.
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Class subjects and members',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Select a class to manage its subjects, students and teachers.',
            ),
            const SizedBox(height: 16),
            if (classes.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: Text('No classes found. Create a class first.'),
                ),
              ),
            for (final item in classes)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(item['name'].toString()),
                  subtitle: Text('Section ${item['section']}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ClassDetailScreen(classData: item, client: client),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.retry});
  final Object error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            error is PostgrestException
                ? (error as PostgrestException).message
                : 'Unable to load data. Check your connection and try again.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

class ClassDetailScreen extends StatefulWidget {
  const ClassDetailScreen({super.key, required this.classData, this.client});
  final Map<String, dynamic> classData;
  final SupabaseClient? client;

  @override
  State<ClassDetailScreen> createState() => _ClassDetailState();
}

class _ClassDetailState extends State<ClassDetailScreen> {
  SupabaseClient get client => widget.client ?? Supabase.instance.client;
  late Future<Map<String, dynamic>> future;
  bool busy = false;
  String get classId => widget.classData['id'].toString();
  @override
  void initState() {
    super.initState();
    reload();
  }

  void reload() {
    future = load();
  }

  Future<Map<String, dynamic>> load() async {
    final data = await Future.wait<dynamic>([
      client
          .from('class_students')
          .select('id,student_id')
          .eq('class_id', classId),
      client
          .from('teacher_assignments')
          .select('id,teacher_id,subject_id')
          .eq('class_id', classId),
      client
          .from('profiles')
          .select('id,full_name,email,role,status')
          .inFilter('role', ['student', 'teacher'])
          .order('full_name'),
      client.from('subjects').select('id,name,code,active').order('name'),
      client
          .from('class_subjects')
          .select('subject_id')
          .eq('class_id', classId),
    ]);
    return {
      'members': List<Map<String, dynamic>>.from(data[0]),
      'assignments': List<Map<String, dynamic>>.from(data[1]),
      'profiles': List<Map<String, dynamic>>.from(data[2]),
      'subjects': List<Map<String, dynamic>>.from(data[3]),
      'subjectLinks': List<Map<String, dynamic>>.from(data[4]),
    };
  }

  Future<void> run(
    Future<dynamic> Function() action,
    String message, {
    String? referencedMessage,
  }) async {
    if (!mounted || busy) return;
    setState(() => busy = true);
    try {
      await action();
      if (!mounted) return;
      showUpdate(message);
      setState(reload);
      try {
        await future;
      } catch (_) {
        // The FutureBuilder shows the error and offers a retry.
      }
    } catch (e) {
      if (mounted) {
        showUpdate(switch (e) {
          PostgrestException(code: '23503') when referencedMessage != null =>
            referencedMessage,
          PostgrestException() => e.message,
          _ => 'The change could not be saved. Check your connection and try again.',
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void showUpdate(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      ) ??
      false;

  String subjectLabel(Map<String, dynamic> subject) =>
      '${subject['name']} (${subject['code']})';

  Future<void> addSubject(List<Map<String, dynamic>> subjects) async {
    String? selected;
    final subjectId = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Add a subject to this class'),
          content: SizedBox(
            width: 440,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Subject'),
              items: [
                for (final subject in subjects)
                  DropdownMenuItem(
                    value: subject['id'] as String,
                    child: Text(
                      subjectLabel(subject),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => update(() => selected = value),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selected == null
                  ? null
                  : () => Navigator.pop(ctx, selected),
              child: const Text('Add to class'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || subjectId == null) return;
    await run(
      () => client.from('class_subjects').insert({
        'class_id': classId,
        'subject_id': subjectId,
      }),
      'Subject added to this class.',
    );
  }

  Future<void> removeSubject(Map<String, dynamic> subject) async {
    if (!await confirm(
      'Remove ${subject['name']} from this class?',
      'Students will stop seeing this subject in their class list.',
    )) {
      return;
    }
    await run(
      () => client
          .from('class_subjects')
          .delete()
          .eq('class_id', classId)
          .eq('subject_id', subject['id']),
      'Subject removed from this class.',
      referencedMessage: 'This subject is still linked to a teacher assignment or quiz in this class.',
    );
  }

  Future<void> enroll(List<Map<String, dynamic>> available) async {
    String? selected;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Enroll student'),
          content: SizedBox(
            width: 440,
            child: DropdownButtonFormField<String>(
              initialValue: selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Student'),
              items: [
                for (final p in available)
                  DropdownMenuItem(
                    value: p['id'].toString(),
                    child: Text(
                      '${p['full_name']} · ${p['email']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => update(() => selected = v),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selected == null
                  ? null
                  : () => Navigator.pop(ctx, selected),
              child: const Text('Enroll'),
            ),
          ],
        ),
      ),
    );
    if (value == null || !mounted) return;
    await run(
      () => client.from('class_students').insert({
        'class_id': classId,
        'student_id': value,
      }),
      'Student enrolled.',
    );
  }

  Future<void> assign(
    List<Map<String, dynamic>> subjects,
    Map<String, List<Map<String, dynamic>>> teachersBySubject,
  ) async {
    String? teacherId, subjectId;
    final selection = await showDialog<({String subjectId, String teacherId})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Assign a teacher to a class subject'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Class subject',
                    ),
                    items: [
                      for (final subject in subjects)
                        DropdownMenuItem(
                          value: subject['id'] as String,
                          child: Text(
                            subjectLabel(subject),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => update(() {
                      subjectId = value;
                      teacherId = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(subjectId),
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Teacher'),
                    disabledHint: const Text('Choose a class subject first'),
                    items: [
                      for (final teacher in teachersBySubject[subjectId] ?? [])
                        DropdownMenuItem(
                          value: teacher['id'] as String,
                          child: Text(
                            '${teacher['full_name']} · ${teacher['email']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: subjectId == null
                        ? null
                        : (value) => update(() => teacherId = value),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: teacherId == null || subjectId == null
                  ? null
                  : () => Navigator.pop(ctx, (
                      teacherId: teacherId!,
                      subjectId: subjectId!,
                    )),
              child: const Text('Assign'),
            ),
          ],
        ),
      ),
    );
    if (selection == null || !mounted) return;
    await run(
      () => client.from('teacher_assignments').insert({
        'class_id': classId,
        'teacher_id': selection.teacherId,
        'subject_id': selection.subjectId,
      }),
      'Teacher assigned to this class subject.',
      referencedMessage: 'This subject is no longer linked to the class. Refresh and try again.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        [
          widget.classData['name'] as String,
          if (widget.classData['section'] case final String section
              when section.isNotEmpty)
            section,
        ].join(' · '),
      ),
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _ErrorView(
            error: snapshot.error!,
            retry: () => setState(reload),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        final members = data['members'] as List<Map<String, dynamic>>;
        final assignments = data['assignments'] as List<Map<String, dynamic>>;
        final profiles = data['profiles'] as List<Map<String, dynamic>>;
        final subjects = data['subjects'] as List<Map<String, dynamic>>;
        final subjectLinks = data['subjectLinks'] as List<Map<String, dynamic>>;
        final profileMap = {for (final p in profiles) p['id']: p};
        final subjectMap = {for (final s in subjects) s['id']: s};
        final enrolled = members.map((m) => m['student_id']).toSet();
        final available = profiles
            .where(
              (p) =>
                  p['role'] == 'student' &&
                  p['status'] == 'active' &&
                  !enrolled.contains(p['id']),
            )
            .toList();
        final teachers = profiles
            .where((p) => p['role'] == 'teacher' && p['status'] == 'active')
            .toList();
        final linkedSubjectIds = subjectLinks
            .map((link) => link['subject_id'])
            .toSet();
        final classSubjects = subjects
            .where((s) => linkedSubjectIds.contains(s['id']))
            .toList();
        final subjectsToAdd = subjects
            .where(
              (s) => s['active'] == true && !linkedSubjectIds.contains(s['id']),
            )
            .toList();
        final assignedPairs = {
          for (final assignment in assignments)
            (assignment['subject_id'], assignment['teacher_id']),
        };
        final teachersBySubject = {
          for (final subject in classSubjects.where((s) => s['active'] == true))
            subject['id'] as String: [
              for (final teacher in teachers)
                if (!assignedPairs.contains((subject['id'], teacher['id'])))
                  teacher,
            ],
        };
        final subjectsToAssign = classSubjects
            .where((s) => teachersBySubject[s['id']]?.isNotEmpty ?? false)
            .toList();
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Class subjects',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton.icon(
                  onPressed: busy || subjectsToAdd.isEmpty
                      ? null
                      : () => addSubject(subjectsToAdd),
                  icon: const Icon(Icons.add),
                  label: const Text('Add subject'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('Enrolled students can see the active subjects here.'),
            if (classSubjects.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('This class has no subjects yet.'),
              ),
            if (subjectsToAdd.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Create or activate more subjects in Subjects to add them here.',
                ),
              ),
            for (final subject in classSubjects)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(subject['name'] as String),
                  subtitle: Text(
                    subject['active'] == true
                        ? '${subject['code']}'
                        : '${subject['code']} · Inactive',
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove ${subject['name']} from this class',
                    onPressed: busy ? null : () => removeSubject(subject),
                    icon: const Icon(Icons.link_off),
                  ),
                ),
              ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Students',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton.icon(
                  onPressed: busy || available.isEmpty
                      ? null
                      : () => enroll(available),
                  icon: const Icon(Icons.person_add_alt),
                  label: const Text('Enroll'),
                ),
              ],
            ),
            if (available.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'No additional active students are available to enroll.',
                ),
              ),
            if (members.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No students enrolled.'),
              ),
            for (final member in members)
              Card(
                child: ListTile(
                  title: Text(
                    profileMap[member['student_id']]?['full_name']
                            ?.toString() ??
                        'Student',
                  ),
                  subtitle: Text(
                    profileMap[member['student_id']]?['email']?.toString() ??
                        '',
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove student',
                    icon: const Icon(Icons.person_remove_outlined),
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirm(
                              'Remove student?',
                              'This removes the student from this class and affects future quiz access.',
                            )) {
                              await run(
                                () => client
                                    .from('class_students')
                                    .delete()
                                    .eq('id', member['id']),
                                'Student removed.',
                              );
                            }
                          },
                  ),
                ),
              ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Teacher assignments',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton.icon(
                  onPressed: busy || subjectsToAssign.isEmpty
                      ? null
                      : () => assign(subjectsToAssign, teachersBySubject),
                  icon: const Icon(Icons.add),
                  label: const Text('Assign'),
                ),
              ],
            ),
            if (subjectsToAssign.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  classSubjects.every((s) => s['active'] != true)
                      ? 'Add an active subject to this class first.'
                      : teachers.isEmpty
                      ? 'An active teacher account is required to create an assignment.'
                      : 'All active teachers already have these class subjects.',
                ),
              ),
            if (assignments.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No teacher assignments.'),
              ),
            for (final item in assignments)
              Card(
                child: ListTile(
                  title: Text(
                    profileMap[item['teacher_id']]?['full_name']?.toString() ??
                        'Teacher',
                  ),
                  subtitle: Text(
                    subjectMap[item['subject_id']]?['name']?.toString() ??
                        'Subject',
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove assignment',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirm(
                              'Remove assignment?',
                              'This removes the teacher’s class and subject assignment.',
                            )) {
                              await run(
                                () => client
                                    .from('teacher_assignments')
                                    .delete()
                                    .eq('id', item['id']),
                                'Assignment removed.',
                              );
                            }
                          },
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
