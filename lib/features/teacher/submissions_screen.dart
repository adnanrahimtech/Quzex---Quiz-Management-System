import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Displays submitted attempts visible under the current teacher's RLS policies.
class TeacherSubmissionsScreen extends StatefulWidget {
  const TeacherSubmissionsScreen({super.key});

  @override
  State<TeacherSubmissionsScreen> createState() =>
      _TeacherSubmissionsScreenState();
}

class _TeacherSubmissionsScreenState extends State<TeacherSubmissionsScreen> {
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

  Future<List<Map<String, dynamic>>> load() async {
    final attempts = await client
        .from('quiz_attempts')
        .select('id,quiz_id,student_id,attempt_number,submitted_at')
        .eq('status', 'submitted')
        .order('submitted_at', ascending: false)
        .limit(100);
    if (attempts.isEmpty) return [];

    final responses = await Future.wait<dynamic>([
      client
          .from('quiz_results')
          .select('attempt_id,status,published_at')
          .inFilter('attempt_id', attempts.map((a) => a['id']).toList()),
      client
          .from('quizzes')
          .select('id,title')
          .inFilter('id', attempts.map((a) => a['quiz_id']).toSet().toList()),
      client
          .from('profiles')
          .select('id,full_name')
          .inFilter(
            'id',
            attempts.map((a) => a['student_id']).toSet().toList(),
          ),
    ]);
    final results = List<Map<String, dynamic>>.from(responses[0]);
    final quizzes = List<Map<String, dynamic>>.from(responses[1]);
    final profiles = List<Map<String, dynamic>>.from(responses[2]);
    final resultMap = {for (final r in results) r['attempt_id']: r};
    final quizMap = {for (final q in quizzes) q['id']: q['title']};
    final profileMap = {for (final p in profiles) p['id']: p['full_name']};
    return [
      for (final a in attempts)
        {
          ...a,
          'result': resultMap[a['id']],
          'quiz_title': quizMap[a['quiz_id']],
          'student_name': profileMap[a['student_id']],
        },
    ];
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load submissions.'),
              TextButton(
                onPressed: () => setState(reload),
                child: const Text('Try again'),
              ),
            ],
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final attempts = snapshot.data!;
      return RefreshIndicator(
        onRefresh: () async {
          setState(reload);
          try {
            await future;
          } catch (_) {
            // The FutureBuilder shows the error and provides a retry action.
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Submissions',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Review the latest 100 submitted attempts for your quizzes.',
            ),
            const SizedBox(height: 16),
            if (attempts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('No submitted attempts yet.')),
              ),
            for (final attempt in attempts)
              Card(
                child: ListTile(
                  title: Text(
                    '${attempt['quiz_title'] ?? 'Quiz'} · ${attempt['student_name'] ?? 'Student'}',
                  ),
                  subtitle: Text(
                    'Attempt ${attempt['attempt_number']} · ${_status(attempt['result'])}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _SubmissionDetail(attempt: attempt),
                      ),
                    );
                    if (mounted) setState(reload);
                  },
                ),
              ),
          ],
        ),
      );
    },
  );
}

String _status(dynamic raw) {
  if (raw is! Map) return 'Result unavailable';
  final releaseAt = DateTime.tryParse(raw['published_at']?.toString() ?? '');
  if (releaseAt != null) {
    return releaseAt.isAfter(DateTime.now()) ? 'Scheduled' : 'Published';
  }
  if (raw['status'] == 'pending') return 'Pending evaluation';
  return 'Ready to publish';
}

class _SubmissionDetail extends StatefulWidget {
  const _SubmissionDetail({required this.attempt});
  final Map<String, dynamic> attempt;
  @override
  State<_SubmissionDetail> createState() => _SubmissionDetailState();
}

class _SubmissionDetailState extends State<_SubmissionDetail> {
  final client = Supabase.instance.client;
  late Future<Map<String, dynamic>> future;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    reload();
  }

  void reload() {
    future = load();
  }

  Future<Map<String, dynamic>> load() async {
    final id = widget.attempt['id'];
    final responses = await Future.wait<dynamic>([
      client
          .from('attempt_questions')
          .select(
            'question_id,position,statement,type,marks,options,correct_answer',
          )
          .eq('attempt_id', id)
          .order('position'),
      client
          .from('student_answers')
          .select('question_id,answer,awarded_marks,feedback')
          .eq('attempt_id', id),
      client
          .from('quiz_results')
          .select('status,published_at,obtained_marks,total_marks,feedback')
          .eq('attempt_id', id)
          .maybeSingle(),
    ]);
    final questions = List<Map<String, dynamic>>.from(responses[0]);
    final answers = List<Map<String, dynamic>>.from(responses[1]);
    return {
      'questions': questions,
      'answers': {for (final a in answers) a['question_id']: a},
      'result': responses[2],
    };
  }

  String answerText(dynamic value, dynamic rawOptions) {
    if (value == null || value == '' || value is List && value.isEmpty) {
      return 'No answer';
    }
    if (value is List) {
      final options = rawOptions is List ? rawOptions : [];
      final labels = {
        for (final o in options.whereType<Map>())
          o['id'].toString(): o['label'].toString(),
      };
      return value
          .map((id) => labels[id.toString()] ?? id.toString())
          .join(', ');
    }
    return value.toString();
  }

  Future<void> grade(
    Map<String, dynamic> question,
    Map<String, dynamic>? answer,
  ) async {
    final values = <String, dynamic>{};
    final key = GlobalKey<FormState>();
    final maximum = num.parse(question['marks'].toString());
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Grade answer'),
        content: SingleChildScrollView(
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: answer?['awarded_marks']?.toString(),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: 'Marks (0–$maximum)'),
                  validator: (v) {
                    final n = num.tryParse(v ?? '');
                    return n == null || !n.isFinite || n < 0 || n > maximum
                        ? 'Enter a mark from 0 to $maximum'
                        : null;
                  },
                  onSaved: (value) => values['marks'] = num.parse(value!),
                ),
                TextFormField(
                  initialValue: answer?['feedback']?.toString(),
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Feedback'),
                  onSaved: (value) => values['feedback'] = value?.trim() ?? '',
                ),
              ],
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
              final form = key.currentState!;
              if (!form.validate()) return;
              form.save();
              Navigator.pop(dialogContext, values);
            },
            child: const Text('Save grade'),
          ),
        ],
      ),
    );
    if (data == null || !mounted) return;
    await run(
      () => client.rpc(
        'grade_answer',
        params: {
          'p_attempt_id': widget.attempt['id'],
          'p_question_id': question['question_id'],
          'p_marks': data['marks'],
          'p_feedback': data['feedback'],
        },
      ),
      'Grade saved.',
    );
  }

  Future<void> publish() async {
    var feedback = '';
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Publish result?'),
        content: TextField(
          onChanged: (value) => feedback = value,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Feedback for the student (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, feedback.trim()),
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    await run(
      () => client.rpc(
        'publish_result',
        params: {'p_attempt_id': widget.attempt['id'], 'p_feedback': text},
      ),
      'Result release saved.',
    );
  }

  Future<void> run(Future<dynamic> Function() operation, String message) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await operation();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      setState(reload);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is PostgrestException
                  ? e.message
                  : 'The operation failed. Check your connection and retry.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Submission review')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not load this submission.'),
                TextButton(
                  onPressed: () => setState(reload),
                  child: const Text('Try again'),
                ),
              ],
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting ||
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        final questions = data['questions'] as List<Map<String, dynamic>>;
        final answers = data['answers'] as Map<dynamic, dynamic>;
        final result = data['result'] as Map<String, dynamic>?;
        final published = result?['published_at'] != null;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              '${widget.attempt['quiz_title'] ?? 'Quiz'} · ${widget.attempt['student_name'] ?? 'Student'}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              '${_status(result)} · ${result?['obtained_marks'] ?? '—'} / ${result?['total_marks'] ?? '—'} marks',
            ),
            const SizedBox(height: 16),
            for (final q in questions)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        q['statement'].toString(),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Answer: ${answerText((answers[q['question_id']] as Map?)?['answer'], q['options'])}',
                      ),
                      Text(
                        'Marks: ${(answers[q['question_id']] as Map?)?['awarded_marks'] ?? 'Pending'} / ${q['marks']}',
                      ),
                      if (q['type'] == 'short' || q['type'] == 'descriptive')
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: busy || published
                                ? null
                                : () => grade(
                                    q,
                                    answers[q['question_id']]
                                        as Map<String, dynamic>?,
                                  ),
                            child: const Text('Grade answer'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed:
                  busy ||
                      result == null ||
                      result['status'] != 'graded' ||
                      published
                  ? null
                  : publish,
              child: const Text('Publish result'),
            ),
            if (published)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('This result is already published or scheduled.'),
              ),
          ],
        );
      },
    ),
  );
}
