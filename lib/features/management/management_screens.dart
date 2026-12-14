import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'class_members_screen.dart';

Future<T?> _showQuizForm<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required List<TextEditingController> controllers,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<T>(
    context: context,
    builder: builder,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierColor: DialogTheme.of(context).barrierColor ?? Colors.black54,
  );
  try {
    final result = await navigator.push(route);
    // The fields can still rebuild while the form's route animates out.
    await route.completed;
    return result;
  } finally {
    for (final controller in controllers) {
      controller.dispose();
    }
  }
}

Future<void> _ensureFirstQuizVersion(
  SupabaseClient client,
  String quizId,
) async {
  await client
      .from('quiz_versions')
      .upsert(
        {'quiz_id': quizId, 'version': 1},
        onConflict: 'quiz_id,version',
        ignoreDuplicates: true,
      );
}

String _quizClassLabel(Map<String, dynamic> schoolClass) =>
    '${schoolClass['name']} ${schoolClass['section'] ?? ''}'.trim();

/// Administrative and teacher tools. All writes are subject to database RLS.
class ManagementScreen extends StatefulWidget {
  const ManagementScreen({
    super.key,
    required this.client,
    required this.section,
    required this.role,
  });
  final SupabaseClient client;
  final String section;
  final String role;

  @override
  State<ManagementScreen> createState() => _ManagementScreenState();
}

/// Edits a draft version only; publication is always performed by the server.
class QuizEditor extends StatefulWidget {
  const QuizEditor({super.key, required this.client, required this.quiz});
  final SupabaseClient client;
  final Map<String, dynamic> quiz;
  @override
  State<QuizEditor> createState() => _QuizEditorState();
}

class _QuizEditorState extends State<QuizEditor> {
  String? versionId;
  String? error;
  bool loading = true;
  bool saving = false;
  List<Map<String, dynamic>> questions = [];
  List<Map<String, dynamic>> classes = [];
  Set<String> assigned = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<PostgrestList> _latestVersion(String quizId) => widget.client
      .from('quiz_versions')
      .select('id')
      .eq('quiz_id', quizId)
      .order('version', ascending: false)
      .limit(1);

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final quizId = widget.quiz['id'] as String;
      var versions = await _latestVersion(quizId);
      if (versions.isEmpty && widget.quiz['status'] == 'draft') {
        await _ensureFirstQuizVersion(widget.client, quizId);
        versions = await _latestVersion(quizId);
      }
      if (versions.isEmpty) {
        throw Exception('This draft has no question version.');
      }
      final id = versions.first['id'] as String;
      final qs = await widget.client
          .from('questions')
          .select()
          .eq('version_id', id)
          .order('position')
          .order('created_at');
      final teacherAssignments = await widget.client
          .from('teacher_assignments')
          .select('classes(id,name,section)')
          .eq('teacher_id', widget.quiz['teacher_id'])
          .eq('subject_id', widget.quiz['subject_id']);
      final eligibleClasses =
          teacherAssignments
              .map((assignment) => assignment['classes'])
              .whereType<Map<String, dynamic>>()
              .toList()
            ..sort((a, b) {
              final byName = (a['name'] as String).compareTo(
                b['name'] as String,
              );
              return byName == 0
                  ? (a['section'] as String).compareTo(b['section'] as String)
                  : byName;
            });
      final links = await widget.client
          .from('quiz_assignments')
          .select('class_id')
          .eq('quiz_id', quizId);
      if (mounted) {
        setState(() {
          versionId = id;
          questions = List<Map<String, dynamic>>.from(qs);
          classes = eligibleClasses;
          assigned = links.map<String>((e) => e['class_id'] as String).toSet();
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> run(Future<void> Function() operation) async {
    if (!mounted || saving) return;
    setState(() => saving = true);
    try {
      await operation();
      if (mounted) await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save changes: $e')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> addQuestion() async {
    if (saving) return;
    final statement = TextEditingController();
    final marks = TextEditingController(text: '1');
    final explanation = TextEditingController();
    final shortAnswer = TextEditingController();
    final options = List.generate(4, (_) => TextEditingController());
    String type = 'single';
    final correct = <int>{0};
    final form = GlobalKey<FormState>();
    final result = await _showQuizForm<Map<String, dynamic>>(
      context: context,
      controllers: [statement, marks, explanation, shortAnswer, ...options],
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Add question'),
          content: SizedBox(
            width: 520,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: statement,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Question'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Enter the question'
                          : null,
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(
                        labelText: 'Question type',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'single',
                          child: Text('Single answer'),
                        ),
                        DropdownMenuItem(
                          value: 'multiple',
                          child: Text('Multiple answers'),
                        ),
                        DropdownMenuItem(
                          value: 'true_false',
                          child: Text('True or false'),
                        ),
                        DropdownMenuItem(
                          value: 'short',
                          child: Text('Short answer'),
                        ),
                        DropdownMenuItem(
                          value: 'descriptive',
                          child: Text('Descriptive (manual grading)'),
                        ),
                      ],
                      onChanged: (v) => update(() {
                        type = v!;
                        correct
                          ..clear()
                          ..add(0);
                      }),
                    ),
                    TextFormField(
                      controller: marks,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Marks'),
                      validator: (v) {
                        final n = num.tryParse(v ?? '');
                        return n == null ||
                                !n.isFinite ||
                                n < 0.01 ||
                                n > 99999999.99
                            ? 'Enter marks between 0.01 and 99,999,999.99'
                            : null;
                      },
                    ),
                    if (type == 'single' || type == 'multiple')
                      ...List.generate(
                        4,
                        (i) => Row(
                          children: [
                            Checkbox(
                              value: correct.contains(i),
                              onChanged: (checked) => update(() {
                                if (type == 'single') correct.clear();
                                if (checked == true) {
                                  correct.add(i);
                                } else {
                                  correct.remove(i);
                                }
                              }),
                            ),
                            Expanded(
                              child: TextFormField(
                                controller: options[i],
                                decoration: InputDecoration(
                                  labelText:
                                      'Option ${i + 1}${i < 2 ? ' (required)' : ''}',
                                ),
                                validator: (v) =>
                                    (i < 2 || correct.contains(i)) &&
                                        (v == null || v.trim().isEmpty)
                                    ? 'Enter an option'
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (type == 'true_false')
                      DropdownButtonFormField<int>(
                        initialValue: correct.first,
                        decoration: const InputDecoration(
                          labelText: 'Correct answer',
                        ),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('True')),
                          DropdownMenuItem(value: 1, child: Text('False')),
                        ],
                        onChanged: (v) => update(() {
                          correct
                            ..clear()
                            ..add(v!);
                        }),
                      ),
                    if (type == 'short')
                      TextFormField(
                        controller: shortAnswer,
                        decoration: const InputDecoration(
                          labelText: 'Accepted answer',
                        ),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Enter the accepted answer'
                            : null,
                      ),
                    TextFormField(
                      controller: explanation,
                      decoration: const InputDecoration(
                        labelText: 'Explanation (released only with review)',
                      ),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!form.currentState!.validate()) return;
                if ((type == 'single' || type == 'multiple') &&
                    correct.isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Select at least one correct option.'),
                    ),
                  );
                  return;
                }
                final labels = <String>[];
                final correctOptions = <int>[];
                if (type == 'true_false') {
                  labels.addAll(['True', 'False']);
                  correctOptions.addAll(correct);
                } else if (type == 'single' || type == 'multiple') {
                  for (var i = 0; i < options.length; i++) {
                    final label = options[i].text.trim();
                    if (label.isEmpty) continue;
                    if (correct.contains(i)) correctOptions.add(labels.length);
                    labels.add(label);
                  }
                }
                Navigator.pop(ctx, {
                  'p_version_id': versionId,
                  'p_statement': statement.text.trim(),
                  'p_type': type,
                  'p_marks': num.parse(marks.text),
                  'p_explanation': explanation.text.trim(),
                  'p_short_answer': type == 'short'
                      ? shortAnswer.text.trim()
                      : '',
                  'p_options': labels,
                  'p_correct_options': correctOptions,
                });
              },
              child: const Text('Add question'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    await run(() async {
      await widget.client.rpc('add_quiz_question', params: result);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.quiz['title'] as String)),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Unable to load draft: $error'),
                TextButton(onPressed: load, child: const Text('Retry')),
              ],
            ),
          )
        : ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                'Assigned classes',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'Choose classes for this draft’s subject. Selections save '
                'automatically and will be preselected when you publish.',
              ),
              if (classes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No classes are assigned to this teacher for the quiz subject. '
                    'Ask an administrator to add a teacher assignment in Memberships.',
                  ),
                )
              else if (assigned.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Select at least one class before publishing.'),
                ),
              for (final c in classes)
                CheckboxListTile(
                  title: Text(_quizClassLabel(c)),
                  value: assigned.contains(c['id']),
                  onChanged: saving
                      ? null
                      : (value) => run(() async {
                          if (value == true) {
                            await widget.client.from('quiz_assignments').insert(
                              {
                                'quiz_id': widget.quiz['id'],
                                'class_id': c['id'],
                              },
                            );
                          } else {
                            await widget.client
                                .from('quiz_assignments')
                                .delete()
                                .eq('quiz_id', widget.quiz['id'])
                                .eq('class_id', c['id']);
                          }
                        }),
                ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Questions',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: saving ? null : addQuestion,
                    icon: const Icon(Icons.add),
                    label: const Text('Add question'),
                  ),
                ],
              ),
              if (questions.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No questions yet. Add at least one before publishing.',
                  ),
                ),
              for (final q in questions)
                Card(
                  child: ListTile(
                    title: Text(q['statement'] as String),
                    subtitle: Text('${q['type']} • ${q['marks']} marks'),
                    trailing: IconButton(
                      tooltip: 'Delete question',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: saving
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Delete question?'),
                                  content: const Text(
                                    'This removes the question and its options from the draft.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true) {
                                await run(() async {
                                  await widget.client
                                      .from('questions')
                                      .delete()
                                      .eq('id', q['id']);
                                });
                              }
                            },
                    ),
                  ),
                ),
            ],
          ),
  );
}

class _PublicationSubject {
  _PublicationSubject(Map<String, dynamic> subject)
    : id = subject['id'] as String,
      label = '${subject['name']} (${subject['code']})';

  final String id;
  final String label;
  final Map<String, String> classes = {};
}

class _PublishQuizDialog extends StatefulWidget {
  const _PublishQuizDialog({
    required this.quiz,
    required this.subjects,
    required this.assignedClasses,
    required this.onPublish,
  });

  final Map<String, dynamic> quiz;
  final Map<String, _PublicationSubject> subjects;
  final Set<String> assignedClasses;
  final Future<void> Function(String subjectId, List<String> classIds)
  onPublish;

  @override
  State<_PublishQuizDialog> createState() => _PublishQuizDialogState();
}

class _PublishQuizDialogState extends State<_PublishQuizDialog> {
  _PublicationSubject? subject;
  final classesBySubject = <String, Set<String>>{};
  Set<String> selectedClasses = {};
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _selectSubject(widget.quiz['subject_id'] as String?);
  }

  void _selectSubject(String? id) {
    final option = widget.subjects[id];
    subject = option;
    selectedClasses = option == null
        ? {}
        : classesBySubject.putIfAbsent(
            option.id,
            () => option.id == widget.quiz['subject_id']
                ? widget.assignedClasses.intersection(
                    option.classes.keys.toSet(),
                  )
                : {},
          );
    error = null;
  }

  Future<void> _submit() async {
    final subjectId = subject?.id;
    if (saving || subjectId == null || selectedClasses.isEmpty) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onPublish(subjectId, selectedClasses.toList());
      if (mounted) Navigator.of(context).pop(true);
    } on PostgrestException catch (failure) {
      if (mounted) {
        setState(() {
          error = failure.code == 'PGRST202'
              ? 'Ask an administrator to apply the class subjects database migration.'
              : failure.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Check your connection and try publishing again.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final availableSubjects = widget.subjects.values.toList()
      ..sort((first, second) => first.label.compareTo(second.label));
    final availableClasses = subject?.classes.entries.toList()
      ?..sort((first, second) => first.value.compareTo(second.value));
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: Text('Publish ${widget.quiz['title']}'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (availableSubjects.isEmpty)
                const Text(
                  'Ask an administrator to assign you an active subject in a '
                  'class under Classes → Manage class.',
                )
              else ...[
                const Text(
                  'Choose a subject and the classes that should receive this '
                  'quiz. Published versions cannot be edited.',
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: subject?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Subject'),
                  hint: const Text('Choose a subject'),
                  items: [
                    for (final option in availableSubjects)
                      DropdownMenuItem(
                        value: option.id,
                        child: Text(
                          option.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (id) => setState(() => _selectSubject(id)),
                ),
                if (availableClasses != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Classes for this subject',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  for (final option in availableClasses)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(option.value),
                      value: selectedClasses.contains(option.key),
                      onChanged: saving
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                selectedClasses.add(option.key);
                              } else {
                                selectedClasses.remove(option.key);
                              }
                              error = null;
                            }),
                    ),
                  if (selectedClasses.isEmpty)
                    const Text('Choose at least one class to publish.'),
                ],
              ],
              if (error case final message?)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: saving || selectedClasses.isEmpty ? null : _submit,
            child: Text(saving ? 'Publishing…' : 'Publish quiz'),
          ),
        ],
      ),
    );
  }
}

class _ManagementScreenState extends State<ManagementScreen> {
  bool loading = true;
  bool openingQuizForm = false;
  bool publishing = false;
  String? error;
  String query = '';
  List<Map<String, dynamic>> rows = [];

  String get table => switch (widget.section) {
    'Users' => 'profiles',
    'Subjects' => 'subjects',
    'Classes' || 'My Classes' => 'classes',
    _ => 'quizzes',
  };

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant ManagementScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section) load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.client
          .from(table)
          .select()
          .order('created_at', ascending: false)
          .limit(100);
      if (mounted) {
        setState(() {
          rows = List<Map<String, dynamic>>.from(data);
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> action(Future<void> Function() work, String success) async {
    if (!mounted) return;
    try {
      await work();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(success)));
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to complete this action: $e')),
        );
      }
    }
  }

  Future<bool> confirm(String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Please confirm'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> changeRole(Map<String, dynamic> row) async {
    if (row['id'] == widget.client.auth.currentUser?.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ask another administrator to change your role.'),
        ),
      );
      return;
    }
    final role = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Change role for ${row['full_name']}'),
        children: ['student', 'teacher', 'admin']
            .map(
              (value) => SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, value),
                child: Text(value == row['role'] ? '$value (current)' : value),
              ),
            )
            .toList(),
      ),
    );
    if (role == null || role == row['role'] || !mounted) return;
    if (await confirm('Change this account’s role to $role?')) {
      await action(() async {
        await widget.client
            .from('profiles')
            .update({'role': role})
            .eq('id', row['id']);
      }, 'Role updated');
    }
  }

  Future<void> editSimple([Map<String, dynamic>? row]) async {
    final targetTable = table;
    final isSubject = targetTable == 'subjects';
    final newClass = row == null && targetTable == 'classes';
    final detailField = isSubject ? 'code' : 'section';
    final form = GlobalKey<FormState>();
    final values = <String, dynamic>{};
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          '${row == null ? 'Add' : 'Edit'} ${isSubject ? 'subject' : 'class'}',
        ),
        content: SizedBox(
          width: 440,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (newClass)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        'After saving, you can add subjects to this class.',
                      ),
                    ),
                  TextFormField(
                    initialValue: row?['name'] as String?,
                    decoration: const InputDecoration(labelText: 'Name'),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Enter a name' : null,
                    onSaved: (value) => values['name'] = value?.trim() ?? '',
                  ),
                  TextFormField(
                    initialValue: row?[detailField] as String?,
                    decoration: InputDecoration(
                      labelText: isSubject ? 'Subject code' : 'Section',
                    ),
                    validator: (v) =>
                        isSubject && (v == null || v.trim().isEmpty)
                        ? 'Enter a code'
                        : null,
                    onSaved: (value) =>
                        values[detailField] = value?.trim() ?? '',
                  ),
                  if (isSubject)
                    TextFormField(
                      initialValue: row?['description'] as String?,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                      ),
                      maxLines: 2,
                      onSaved: (value) =>
                          values['description'] = value?.trim() ?? '',
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final formState = form.currentState!;
              if (!formState.validate()) return;
              formState.save();
              Navigator.pop(dialogContext, values);
            },
            child: Text(newClass ? 'Save and add subjects' : 'Save'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (newClass) {
      Map<String, dynamic>? created;
      await action(() async {
        created = await widget.client
            .from('classes')
            .insert(result)
            .select('id,name,section')
            .single();
      }, 'Class created');
      if (mounted && created != null) await _manageClass(created!);
      return;
    }
    await action(() async {
      if (row == null) {
        await widget.client.from(targetTable).insert(result);
      } else {
        await widget.client
            .from(targetTable)
            .update(result)
            .eq('id', row['id']);
      }
    }, 'Saved successfully');
  }

  Future<void> _manageClass(Map<String, dynamic> row) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              ClassDetailScreen(classData: row, client: widget.client),
        ),
      );

  Future<bool> _hasClassAssignments(String quizId) async {
    final assignments = await widget.client
        .from('quiz_assignments')
        .select('class_id')
        .eq('quiz_id', quizId)
        .limit(1);
    return assignments.isNotEmpty;
  }

  Future<void> _openQuizEditor(Map<String, dynamic> quiz) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuizEditor(client: widget.client, quiz: quiz),
      ),
    );
    if (mounted) await load();
  }

  Future<void> _publishQuiz(Map<String, dynamic> quiz) async {
    if (!mounted || publishing) return;
    publishing = true;
    try {
      final quizId = quiz['id'] as String;
      final results = await Future.wait<PostgrestList>([
        widget.client
            .from('teacher_assignments')
            .select(
              'subjects!inner(id,name,code),classes!inner(id,name,section)',
            )
            .eq('teacher_id', quiz['teacher_id'])
            .eq('subjects.active', true),
        widget.client
            .from('quiz_assignments')
            .select('class_id')
            .eq('quiz_id', quizId),
      ]);
      final subjects = <String, _PublicationSubject>{};
      for (final assignment in results[0]) {
        final subject = assignment['subjects'] as Map<String, dynamic>;
        final schoolClass = assignment['classes'] as Map<String, dynamic>;
        final option = subjects.putIfAbsent(
          subject['id'] as String,
          () => _PublicationSubject(subject),
        );
        option.classes[schoolClass['id'] as String] = _quizClassLabel(
          schoolClass,
        );
      }
      if (!mounted) return;
      final client = widget.client;
      final published = await showDialog<bool>(
        context: context,
        builder: (_) => _PublishQuizDialog(
          quiz: quiz,
          subjects: subjects,
          assignedClasses: results[1]
              .map((row) => row['class_id'] as String)
              .toSet(),
          onPublish: (subjectId, classIds) async {
            await client.rpc(
              'publish_class_quiz',
              params: {
                'p_quiz_id': quizId,
                'p_subject_id': subjectId,
                'p_class_ids': classIds,
              },
            );
          },
        ),
      );
      if (!mounted || published != true) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Quiz published')));
      await load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not load publishing options. Check your connection and try again.',
            ),
          ),
        );
      }
    } finally {
      publishing = false;
    }
  }

  Future<void> editQuiz([Map<String, dynamic>? quiz]) async {
    final teacherId = widget.client.auth.currentUser?.id;
    if (openingQuizForm || teacherId == null) return;
    setState(() => openingQuizForm = true);
    try {
      final assignments = await widget.client
          .from('teacher_assignments')
          .select('subjects!inner(id,name)')
          .eq('teacher_id', teacherId)
          .eq('subjects.active', true);
      final subjectsById = <String, Map<String, dynamic>>{};
      for (final assignment in assignments) {
        final subject = assignment['subjects'] as Map<String, dynamic>;
        subjectsById[subject['id'] as String] = subject;
      }
      final subjects = subjectsById.values.toList()
        ..sort(
          (left, right) =>
              (left['name'] as String).compareTo(right['name'] as String),
        );
      final subjectId = quiz?['subject_id'] as String?;
      if (subjectId != null && !subjects.any((s) => s['id'] == subjectId)) {
        final currentSubject = await widget.client
            .from('subjects')
            .select('id,name')
            .eq('id', subjectId)
            .maybeSingle();
        subjects.insert(
          0,
          currentSubject ?? {'id': subjectId, 'name': 'Current subject'},
        );
      }
      final subjectLocked =
          quiz != null && await _hasClassAssignments(quiz['id'] as String);
      if (!mounted) return;
      if (subjects.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ask an administrator to assign you an active subject and class '
              'before creating a quiz.',
            ),
          ),
        );
        return;
      }
      final title = TextEditingController(
        text: quiz?['title'] as String? ?? '',
      );
      final description = TextEditingController(
        text: quiz?['description'] as String? ?? '',
      );
      final instructions = TextEditingController(
        text: quiz?['instructions'] as String? ?? '',
      );
      final duration = TextEditingController(
        text: '${quiz?['duration_minutes'] ?? 30}',
      );
      final attempts = TextEditingController(
        text: '${quiz?['max_attempts'] ?? 1}',
      );
      final pass = TextEditingController(
        text: '${quiz?['passing_percentage'] ?? 50}',
      );
      String formatLocalDate(DateTime value) => value
          .toLocal()
          .toIso8601String()
          .substring(0, 16)
          .replaceFirst('T', ' ');
      String localDate(dynamic value) =>
          value == null ? '' : formatLocalDate(DateTime.parse(value as String));
      DateTime? parseLocalDate(String? value, String field) {
        final input = value?.trim() ?? '';
        if (input.isEmpty) return null;
        final existing = quiz?[field] as String?;
        if (existing != null && input == localDate(existing)) {
          return DateTime.parse(existing);
        }
        final parsed = DateTime.tryParse(input);
        if (parsed == null || input != formatLocalDate(parsed)) return null;
        return parsed;
      }

      String? dateError(String? input, String field) =>
          (input?.trim().isNotEmpty ?? false) &&
              parseLocalDate(input, field) == null
          ? 'Use a valid local date and time in YYYY-MM-DD HH:MM format'
          : null;
      final starts = TextEditingController(text: localDate(quiz?['starts_at']));
      final closes = TextEditingController(text: localDate(quiz?['closes_at']));
      final release = TextEditingController(
        text: localDate(quiz?['result_release_at']),
      );
      String selected = subjectId ?? subjects.first['id'] as String;
      String difficulty = quiz?['difficulty'] as String? ?? 'medium';
      bool randomQuestions = quiz?['randomize_questions'] as bool? ?? false;
      bool randomOptions = quiz?['randomize_options'] as bool? ?? false;
      bool review = quiz?['allow_review'] as bool? ?? false;
      final form = GlobalKey<FormState>();
      final result = await _showQuizForm<Map<String, dynamic>>(
        context: context,
        controllers: [
          title,
          description,
          instructions,
          duration,
          attempts,
          pass,
          starts,
          closes,
          release,
        ],
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text(quiz == null ? 'Create quiz draft' : 'Edit quiz draft'),
            content: SizedBox(
              width: 500,
              child: Form(
                key: form,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: title,
                        decoration: const InputDecoration(labelText: 'Title'),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Enter a title'
                            : null,
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: selected,
                        decoration: const InputDecoration(labelText: 'Subject'),
                        items: subjects
                            .map(
                              (s) => DropdownMenuItem(
                                value: s['id'] as String,
                                child: Text(s['name'] as String),
                              ),
                            )
                            .toList(),
                        onChanged: subjectLocked
                            ? null
                            : (v) => update(() => selected = v!),
                      ),
                      if (subjectLocked)
                        const Padding(
                          padding: EdgeInsets.only(top: 4, bottom: 8),
                          child: Text(
                            'Remove the assigned classes in Questions and '
                            'classes before changing the subject.',
                          ),
                        ),
                      TextFormField(
                        controller: description,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                        ),
                        maxLines: 2,
                      ),
                      TextFormField(
                        controller: instructions,
                        decoration: const InputDecoration(
                          labelText: 'Instructions',
                        ),
                        maxLines: 2,
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: difficulty,
                        decoration: const InputDecoration(
                          labelText: 'Difficulty',
                        ),
                        items: ['easy', 'medium', 'hard']
                            .map(
                              (v) => DropdownMenuItem(value: v, child: Text(v)),
                            )
                            .toList(),
                        onChanged: (v) => update(() => difficulty = v!),
                      ),
                      TextFormField(
                        controller: duration,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Duration in minutes',
                        ),
                        validator: (v) {
                          final n = int.tryParse(v ?? '');
                          return n == null || n < 1 || n > 1440
                              ? 'Enter 1–1440 minutes'
                              : null;
                        },
                      ),
                      TextFormField(
                        controller: attempts,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Maximum attempts',
                        ),
                        validator: (v) {
                          final n = int.tryParse(v ?? '');
                          return n == null || n < 1 || n > 100
                              ? 'Enter 1–100'
                              : null;
                        },
                      ),
                      TextFormField(
                        controller: pass,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Passing percentage',
                        ),
                        validator: (v) {
                          final n = num.tryParse(v ?? '');
                          return n == null || !n.isFinite || n < 0 || n > 100
                              ? 'Enter 0–100'
                              : null;
                        },
                      ),
                      TextFormField(
                        controller: starts,
                        decoration: const InputDecoration(
                          labelText: 'Starts at (local time)',
                          hintText: 'YYYY-MM-DD HH:MM',
                        ),
                        validator: (v) => dateError(v, 'starts_at'),
                      ),
                      TextFormField(
                        controller: closes,
                        decoration: const InputDecoration(
                          labelText: 'Closes at (local time)',
                          hintText: 'YYYY-MM-DD HH:MM',
                        ),
                        validator: (v) {
                          final error = dateError(v, 'closes_at');
                          if (error != null) return error;
                          final start = parseLocalDate(
                            starts.text,
                            'starts_at',
                          );
                          final end = parseLocalDate(v, 'closes_at');
                          return end != null &&
                                  start != null &&
                                  !end.isAfter(start)
                              ? 'Choose a closing time after the start'
                              : null;
                        },
                      ),
                      TextFormField(
                        controller: release,
                        decoration: const InputDecoration(
                          labelText: 'Result release (optional, local time)',
                          hintText: 'YYYY-MM-DD HH:MM',
                        ),
                        validator: (v) => dateError(v, 'result_release_at'),
                      ),
                      SwitchListTile(
                        value: randomQuestions,
                        onChanged: (v) => update(() => randomQuestions = v),
                        title: const Text('Randomize questions'),
                      ),
                      SwitchListTile(
                        value: randomOptions,
                        onChanged: (v) => update(() => randomOptions = v),
                        title: const Text('Randomize options'),
                      ),
                      SwitchListTile(
                        value: review,
                        onChanged: (v) => update(() => review = v),
                        title: const Text('Allow answer review when released'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (form.currentState!.validate()) {
                    Navigator.pop(ctx, {
                      'title': title.text.trim(),
                      'subject_id': selected,
                      'description': description.text.trim(),
                      'instructions': instructions.text.trim(),
                      'difficulty': difficulty,
                      'duration_minutes': int.parse(duration.text),
                      'max_attempts': int.parse(attempts.text),
                      'passing_percentage': num.parse(pass.text),
                      'starts_at': parseLocalDate(
                        starts.text,
                        'starts_at',
                      )?.toUtc().toIso8601String(),
                      'closes_at': parseLocalDate(
                        closes.text,
                        'closes_at',
                      )?.toUtc().toIso8601String(),
                      'result_release_at': parseLocalDate(
                        release.text,
                        'result_release_at',
                      )?.toUtc().toIso8601String(),
                      'randomize_questions': randomQuestions,
                      'randomize_options': randomOptions,
                      'allow_review': review,
                    });
                  }
                },
                child: const Text('Save draft'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || result == null) return;
      await action(() async {
        if (quiz == null) {
          final quizId = const Uuid().v4();
          result['id'] = quizId;
          result['teacher_id'] = teacherId;
          await widget.client.from('quizzes').insert(result);
          try {
            await _ensureFirstQuizVersion(widget.client, quizId);
          } catch (_) {
            if (mounted) await load();
            throw StateError(
              'The draft was saved. Open Questions and classes to retry '
              'setting up its question version.',
            );
          }
        } else {
          final quizId = quiz['id'] as String;
          if (result['subject_id'] == subjectId) {
            result.remove('subject_id');
          } else if (await _hasClassAssignments(quizId)) {
            throw StateError(
              'Remove the assigned classes before changing the subject.',
            );
          }
          final saved = await widget.client
              .from('quizzes')
              .update(result)
              .eq('id', quizId)
              .eq('status', 'draft')
              .select('id')
              .maybeSingle();
          if (saved == null) {
            if (mounted) await load();
            throw StateError('This quiz is no longer an editable draft.');
          }
        }
      }, 'Draft saved');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to open quiz editor: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => openingQuizForm = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManage = widget.role == 'admin';
    final filtered = rows
        .where(
          (r) => r.values.any(
            (v) => v.toString().toLowerCase().contains(query.toLowerCase()),
          ),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            Text(
              widget.section,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if ((canManage && (table == 'subjects' || table == 'classes')) ||
                (table == 'quizzes' && widget.role == 'teacher'))
              FilledButton.icon(
                onPressed: table == 'quizzes'
                    ? openingQuizForm
                          ? null
                          : () => editQuiz()
                    : () => editSimple(),
                icon: const Icon(Icons.add),
                label: Text(
                  table == 'quizzes'
                      ? 'Create quiz'
                      : 'Add ${table == 'subjects' ? 'subject' : 'class'}',
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Search loaded records',
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        const SizedBox(height: 16),
        if (loading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (error != null)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load ${widget.section.toLowerCase()}: $error',
                  ),
                  TextButton(onPressed: load, child: const Text('Try again')),
                ],
              ),
            ),
          )
        else if (filtered.isEmpty)
          const Expanded(
            child: Center(child: Text('No matching records found.')),
          )
        else
          Expanded(
            child: RefreshIndicator(
              onRefresh: load,
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (context, i) {
                  final row = filtered[i];
                  final awaitsReview =
                      table == 'profiles' &&
                      const {'pending', 'rejected'}.contains(row['status']);
                  final status = row['status'];
                  final teacherDraft =
                      table == 'quizzes' &&
                      widget.role == 'teacher' &&
                      status == 'draft';
                  final canCloseQuiz =
                      table == 'quizzes' &&
                      (canManage || widget.role == 'teacher') &&
                      status == 'published';
                  final canArchiveQuiz =
                      table == 'quizzes' &&
                      (canManage || widget.role == 'teacher') &&
                      status == 'closed';
                  final canManageRecord =
                      canManage && (table == 'classes' || table == 'subjects');
                  final canManageClass = canManage && table == 'classes';
                  final canManageProfile =
                      canManage &&
                      table == 'profiles' &&
                      !awaitsReview &&
                      row['id'] != widget.client.auth.currentUser?.id;
                  final hasActions =
                      canManageRecord ||
                      canManageProfile ||
                      teacherDraft ||
                      canCloseQuiz ||
                      canArchiveQuiz;
                  final title =
                      (row['name'] ??
                              row['title'] ??
                              row['full_name'] ??
                              'Unnamed')
                          .toString();
                  final subtitle = switch (table) {
                    'profiles' when awaitsReview =>
                      row['status'] == 'pending'
                          ? 'Awaiting review in Approvals'
                          : 'Account request declined',
                    'profiles' =>
                      '${row['email']} • ${row['role']} • ${row['status']}',
                    'subjects' =>
                      '${row['code']} • ${row['active'] == true ? 'Active' : 'Inactive'}',
                    'classes' =>
                      '${row['section']}'.trim().isEmpty
                          ? null
                          : 'Section ${row['section']}',
                    _ =>
                      '${row['status']} • ${row['difficulty']} • ${row['duration_minutes']} min',
                  };
                  return Card(
                    child: ListTile(
                      title: Text(title),
                      subtitle: subtitle == null ? null : Text(subtitle),
                      onTap: canManageClass ? () => _manageClass(row) : null,
                      trailing: !hasActions
                          ? null
                          : PopupMenuButton<String>(
                              onSelected: (choice) async {
                                if (choice == 'manage-class' && mounted) {
                                  await _manageClass(row);
                                }
                                if (choice == 'edit') {
                                  if (table == 'quizzes') {
                                    await editQuiz(row);
                                  } else {
                                    await editSimple(row);
                                  }
                                }
                                if (choice == 'delete' &&
                                    await confirm(
                                      'Delete $title? This may be blocked if academic records depend on it.',
                                    )) {
                                  await action(() async {
                                    await widget.client
                                        .from(table)
                                        .delete()
                                        .eq('id', row['id']);
                                  }, 'Deleted');
                                }
                                if (choice == 'status' &&
                                    await confirm(
                                      '${row['status'] == 'active' ? 'Suspend' : 'Activate'} this account?',
                                    )) {
                                  await action(() async {
                                    await widget.client
                                        .from('profiles')
                                        .update({
                                          'status': row['status'] == 'active'
                                              ? 'suspended'
                                              : 'active',
                                        })
                                        .eq('id', row['id']);
                                  }, 'Account status updated');
                                }
                                if (choice == 'role') {
                                  await changeRole(row);
                                }
                                if (choice == 'questions' && mounted) {
                                  await _openQuizEditor(row);
                                }
                                if (choice == 'publish') {
                                  await _publishQuiz(row);
                                }
                                if (choice == 'discard-draft' &&
                                    await confirm(
                                      'Delete this draft and all its questions?',
                                    )) {
                                  await action(() async {
                                    await widget.client.rpc(
                                      'delete_quiz_draft',
                                      params: {'p_quiz_id': row['id']},
                                    );
                                  }, 'Draft deleted');
                                }
                                if (choice == 'close' || choice == 'archive') {
                                  final closing = choice == 'close';
                                  if (await confirm(
                                    closing
                                        ? 'Close this quiz to new attempts? '
                                              'Students can finish attempts '
                                              'they already started.'
                                        : 'Archive this closed quiz? '
                                              'Existing results remain available.',
                                  )) {
                                    await action(
                                      () async {
                                        await widget.client.rpc(
                                          'set_quiz_status',
                                          params: {
                                            'p_quiz_id': row['id'],
                                            'p_status': closing
                                                ? 'closed'
                                                : 'archived',
                                          },
                                        );
                                      },
                                      closing ? 'Quiz closed' : 'Quiz archived',
                                    );
                                  }
                                }
                              },
                              itemBuilder: (_) => [
                                if (canManageClass)
                                  const PopupMenuItem(
                                    value: 'manage-class',
                                    child: Text('Manage class'),
                                  ),
                                if (canManageRecord || teacherDraft)
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit'),
                                  ),
                                if (canManageRecord)
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete'),
                                  ),
                                if (canManageProfile)
                                  const PopupMenuItem(
                                    value: 'status',
                                    child: Text('Change account status'),
                                  ),
                                if (canManageProfile)
                                  const PopupMenuItem(
                                    value: 'role',
                                    child: Text('Change role'),
                                  ),
                                if (teacherDraft) ...[
                                  const PopupMenuItem(
                                    value: 'questions',
                                    child: Text('Questions and classes'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'publish',
                                    child: Text('Publish'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'discard-draft',
                                    child: Text('Delete draft'),
                                  ),
                                ],
                                if (canCloseQuiz)
                                  const PopupMenuItem(
                                    value: 'close',
                                    child: Text('Close quiz'),
                                  ),
                                if (canArchiveQuiz)
                                  const PopupMenuItem(
                                    value: 'archive',
                                    child: Text('Archive quiz'),
                                  ),
                              ],
                            ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
