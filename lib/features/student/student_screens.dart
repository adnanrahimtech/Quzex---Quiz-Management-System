import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Student screens use only the signed-in user's Supabase session. Eligibility,
/// deadlines, grading and publication are enforced by database functions.
final _db = Supabase.instance.client;

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Map<String, dynamic>> _rows(dynamic value) {
  if (value is List) return value.map(_map).toList();
  if (value is Map && value['data'] is List) {
    return (value['data'] as List).map(_map).toList();
  }
  return [];
}

String _text(dynamic value, [String fallback = '']) =>
    value == null ? fallback : value.toString();
String _date(dynamic value) {
  final date = DateTime.tryParse(_text(value));
  if (date == null) return 'Not scheduled';
  final local = date.toLocal();
  return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

String _quizWindow(Map<String, dynamic> quiz, DateTime now) {
  final opens = DateTime.tryParse(_text(quiz['starts_at'] ?? quiz['start_at']));
  final closes = DateTime.tryParse(_text(quiz['closes_at'] ?? quiz['end_at']));
  if (closes != null && !now.isBefore(closes)) return 'Closed';
  if (opens != null && now.isBefore(opens)) return 'Upcoming';
  return opens == null || closes == null ? '' : 'Open now';
}

String _message(Object error) {
  if (error is PostgrestException) return error.message;
  if (error is AuthException) return error.message;
  if (error is FormatException) return error.message;
  return 'Could not connect. Check your connection and try again.';
}

Future<void> _finishRefresh(Future<dynamic> request) async {
  try {
    await request;
  } catch (_) {
    // The FutureBuilder shows the error and offers a retry.
  }
}

class _AsyncError extends StatelessWidget {
  const _AsyncError(this.error, this.retry);
  final Object error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 40),
          const SizedBox(height: 12),
          Text(_message(error), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

/// Lists the subject catalog of each class the student is enrolled in.
class StudentClassesScreen extends StatefulWidget {
  const StudentClassesScreen({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<StudentClassesScreen> createState() => _StudentClassesScreenState();
}

class _StudentClassesScreenState extends State<StudentClassesScreen> {
  late Future<PostgrestList> _classes = _loadClasses();

  Future<PostgrestList> _loadClasses() async {
    final enrollments = await widget.client
        .from('class_students')
        .select(
          'classes(id,name,section,class_subjects(subjects(id,name,code,description,active)))',
        );
    return enrollments
        .map((row) => _map(row['classes']))
        .where((schoolClass) => schoolClass.isNotEmpty)
        .toList()
      ..sort((a, b) => _classLabel(a).compareTo(_classLabel(b)));
  }

  String _classLabel(Map<String, dynamic> schoolClass) {
    final name = _text(schoolClass['name']);
    final section = _text(schoolClass['section']).trim();
    return section.isEmpty ? name : '$name · $section';
  }

  void _refresh() {
    setState(() {
      _classes = _loadClasses();
    });
  }

  Widget _classCard(BuildContext context, Map<String, dynamic> schoolClass) {
    final subjects =
        _rows(schoolClass['class_subjects'])
            .map((row) => _map(row['subjects']))
            .where((subject) => subject['active'] == true)
            .toList()
          ..sort((a, b) => _text(a['name']).compareTo(_text(b['name'])));
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _classLabel(schoolClass),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (subjects.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('No subjects have been added to this class yet.'),
              ),
            for (final subject in subjects)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(_text(subject['name'])),
                subtitle: Text(
                  [
                    _text(subject['code']),
                    _text(subject['description']).trim(),
                  ].where((part) => part.isNotEmpty).join(' · '),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PostgrestList>(
    future: _classes,
    builder: (context, snapshot) {
      if (snapshot.hasError) return _AsyncError(snapshot.error!, _refresh);
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final classes = snapshot.requireData;
      return RefreshIndicator(
        onRefresh: () {
          _refresh();
          return _finishRefresh(_classes);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Subjects by class',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            if (classes.isEmpty)
              const Text(
                'You are not enrolled in any classes yet. '
                'You can request a class from your profile.',
              ),
            for (final schoolClass in classes) _classCard(context, schoolClass),
          ],
        ),
      );
    },
  );
}

/// Lists the quizzes the current student is eligible to see.
class StudentQuizzesScreen extends StatefulWidget {
  const StudentQuizzesScreen({super.key, this.client});
  final SupabaseClient? client;

  @override
  State<StudentQuizzesScreen> createState() => _StudentQuizzesScreenState();
}

class _StudentQuizzesScreenState extends State<StudentQuizzesScreen> {
  late Future<dynamic> _future;
  final _search = TextEditingController();
  String _subject = '', _difficulty = '', _window = '';
  SupabaseClient get _client => widget.client ?? _db;
  @override
  void initState() {
    super.initState();
    _reload();
    _search.addListener(_onSearch);
  }

  void _onSearch() => setState(() {});
  void _reload() {
    _future = _client.rpc('available_quizzes');
  }

  @override
  void dispose() {
    _search.removeListener(_onSearch);
    _search.dispose();
    super.dispose();
  }

  Future<void> _open(Map<String, dynamic> quiz) async {
    final client = _client;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _QuizDetails(client: client, quiz: quiz),
      ),
    );
    if (mounted) setState(_reload);
  }

  Widget _filter({
    required String label,
    required String allLabel,
    required List<String> options,
    required String selected,
    required ValueChanged<String> onChanged,
  }) => SizedBox(
    width: 176,
    child: InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isDense: true,
          isExpanded: true,
          value: options.contains(selected) ? selected : '',
          onChanged: (value) => onChanged(value ?? ''),
          items: [
            DropdownMenuItem(value: '', child: Text(allLabel)),
            for (final option in options)
              DropdownMenuItem(
                value: option,
                child: Text(option, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _AsyncError(snapshot.error!, () => setState(_reload));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final all = _rows(snapshot.data);
      final query = _search.text.toLowerCase().trim();
      final subjects =
          all
              .map((q) => _text(q['subject_name']))
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
      final difficulties =
          all
              .map((q) => _text(q['difficulty']))
              .where((d) => d.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
      final subject = subjects.contains(_subject) ? _subject : '';
      final difficulty = difficulties.contains(_difficulty) ? _difficulty : '';
      final now = DateTime.now();
      final rows = all.where((q) {
        if (subject.isNotEmpty && q['subject_name'] != subject) return false;
        if (difficulty.isNotEmpty && q['difficulty'] != difficulty) {
          return false;
        }
        if (_window.isNotEmpty && _quizWindow(q, now) != _window) return false;
        return '${q['title']} ${q['subject_name'] ?? ''} ${q['difficulty'] ?? ''}'
            .toLowerCase()
            .contains(query);
      }).toList();
      return RefreshIndicator(
        onRefresh: () {
          setState(_reload);
          return _finishRefresh(_future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Your quizzes',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Quizzes assigned to your classes',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search title, subject or difficulty',
                border: OutlineInputBorder(),
              ),
            ),
            if (all.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _filter(
                    label: 'Subjects',
                    allLabel: 'All subjects',
                    options: subjects,
                    selected: _subject,
                    onChanged: (value) => setState(() => _subject = value),
                  ),
                  _filter(
                    label: 'Difficulty',
                    allLabel: 'All levels',
                    options: difficulties,
                    selected: _difficulty,
                    onChanged: (value) => setState(() => _difficulty = value),
                  ),
                  _filter(
                    label: 'Quiz windows',
                    allLabel: 'All windows',
                    options: const ['Open now', 'Upcoming', 'Closed'],
                    selected: _window,
                    onChanged: (value) => setState(() => _window = value),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            if (all.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 44),
                child: Center(
                  child: Text(
                    'No published quizzes are assigned to your classes yet. '
                    'Ask your teacher if you expected to see one.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 44),
                child: Center(
                  child: Text('No quizzes match your search or filters.'),
                ),
              ),
            for (final quiz in rows)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  leading: const CircleAvatar(child: Icon(Icons.quiz_outlined)),
                  title: Text(
                    _text(quiz['title'], 'Quiz'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    [
                      '${_text(quiz['subject_name'], 'Assigned quiz')} · ${_text(quiz['duration_minutes'], '—')} min',
                      [
                        _quizWindow(quiz, now),
                        'Closes ${_date(quiz['closes_at'] ?? quiz['end_at'])}',
                      ].where((label) => label.isNotEmpty).join(' · '),
                    ].join('\n'),
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(quiz),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _QuizDetails extends StatefulWidget {
  const _QuizDetails({required this.client, required this.quiz});
  final SupabaseClient client;
  final Map<String, dynamic> quiz;
  @override
  State<_QuizDetails> createState() => _QuizDetailsState();
}

class _QuizDetailsState extends State<_QuizDetails> {
  bool _busy = false;
  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final value = await widget.client.rpc(
        'start_quiz_attempt',
        params: {'p_quiz_id': widget.quiz['id'] ?? widget.quiz['quiz_id']},
      );
      final row = value is List && value.isNotEmpty
          ? _map(value.first)
          : _map(value);
      final id = value is String ? value : row['attempt_id'] ?? row['id'];
      if (id == null) {
        throw const FormatException('The server did not return an attempt ID.');
      }
      if (!mounted) return;
      final client = widget.client;
      final completed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) =>
              _AttemptScreen(client: client, attemptId: id.toString()),
        ),
      );
      if (completed == true && mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.quiz;
    final attemptsUsed = q['attempts_used'];
    final maxAttempts = q['max_attempts'];
    return PopScope<void>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Quiz details')),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              _text(q['title'], 'Quiz'),
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(_text(q['description'], '')),
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Before you begin',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Duration: ${_text(q['duration_minutes'], '—')} minutes',
                    ),
                    Text('Opens: ${_date(q['starts_at'] ?? q['start_at'])}'),
                    Text('Closes: ${_date(q['closes_at'] ?? q['end_at'])}'),
                    if (q['total_questions'] != null)
                      Text('Questions: ${q['total_questions']}'),
                    if (q['total_marks'] != null)
                      Text('Total marks: ${q['total_marks']}'),
                    if (maxAttempts != null)
                      Text(
                        attemptsUsed == null
                            ? 'Maximum attempts: $maxAttempts'
                            : 'Attempts used: $attemptsUsed of $maxAttempts',
                      ),
                    if (q['instructions'] != null) ...[
                      const SizedBox(height: 16),
                      Text(_text(q['instructions'])),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : _start,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow),
              label: const Text('Start or resume quiz'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttemptScreen extends StatefulWidget {
  const _AttemptScreen({required this.client, required this.attemptId});
  final SupabaseClient client;
  final String attemptId;
  @override
  State<_AttemptScreen> createState() => _AttemptScreenState();
}

class _AttemptScreenState extends State<_AttemptScreen> {
  bool _loading = true, _busy = false;
  Future<bool>? _savingFuture;
  final Stopwatch _elapsed = Stopwatch();
  Duration? _initialRemaining;
  Object? _error;
  Map<String, dynamic> _attempt = {};
  List<Map<String, dynamic>> _questions = [];
  final Map<String, dynamic> _answers = {};
  final Set<String> _marked = {};
  final Set<String> _dirty = {};
  int _index = 0, _textRevision = 0;
  Timer? _clock, _debounce;
  DialogRoute<bool>? _submissionConfirmation;
  bool get _expired =>
      _initialRemaining != null && _elapsed.elapsed >= _initialRemaining!;
  bool get _canEdit => !_busy && !_expired;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _debounce?.cancel();
    if (_dirty.isNotEmpty && !_expired) unawaited(_save());
    super.dispose();
  }

  String _id(Map<String, dynamic> q) => _text(q['question_id'] ?? q['id']);
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.client.rpc(
        'get_attempt',
        params: {'p_attempt_id': widget.attemptId},
      );
      final data = result is List && result.isNotEmpty
          ? _map(result.first)
          : _map(result);
      final attempt = data['attempt'] is Map ? _map(data['attempt']) : data;
      final questions = _rows(data['questions'] ?? data['attempt_questions']);
      if (!const {'in_progress', 'submitted'}.contains(attempt['status'])) {
        throw const FormatException('The quiz attempt could not be loaded.');
      }
      if (attempt['status'] == 'in_progress' && questions.isEmpty) {
        throw const FormatException(
          'No questions were returned for this attempt.',
        );
      }
      if (!mounted) return;
      setState(() {
        _attempt = attempt;
        _questions = questions;
        final serverTime = DateTime.tryParse(
          _text(_attempt['server_time'] ?? data['server_time']),
        );
        final expiry = DateTime.tryParse(_text(_attempt['expires_at']));
        _initialRemaining = serverTime != null && expiry != null
            ? expiry.difference(serverTime)
            : null;
        _elapsed
          ..reset()
          ..start();
        for (final q in questions) {
          final id = _id(q);
          final answer = q['answer'] ?? q['saved_answer'];
          if (answer != null) _answers[id] = answer;
          if (q['marked_for_review'] == true || q['marked'] == true) {
            _marked.add(id);
          }
        }
        _loading = false;
      });
      _clock?.cancel();
      if (_attempt['status'] == 'in_progress') {
        _clock = Timer.periodic(const Duration(seconds: 1), _tick);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _tick(Timer timer) {
    if (!mounted) return;
    setState(() {});
    if (!_expired) return;
    timer.cancel();
    final confirmation = _submissionConfirmation;
    if (confirmation != null && confirmation.isActive) {
      confirmation.navigator?.removeRoute(confirmation);
    } else {
      unawaited(_submit());
    }
  }

  void _change(String id, dynamic answer) {
    if (!_canEdit) return;
    setState(() {
      _answers[id] = answer;
      _dirty.add(id);
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _save);
  }

  Future<bool> _save() => _savingFuture ??= _saveChanges().whenComplete(() {
    _savingFuture = null;
  });

  Future<void> _saveAndLeave() async {
    if (_busy) return;
    setState(() => _busy = true);
    _debounce?.cancel();
    final saved = await _save();
    if (!mounted) return;
    setState(() => _busy = false);
    if (_expired) {
      await _submit();
    } else if (saved && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<bool> _saveChanges() async {
    try {
      while (_dirty.isNotEmpty) {
        final id = _dirty.first;
        _dirty.remove(id);
        try {
          await widget.client.rpc(
            'save_answer',
            params: {
              'p_attempt_id': widget.attemptId,
              'p_question_id': id,
              'p_answer': _answers[id],
              'p_marked': _marked.contains(id),
            },
          );
        } catch (_) {
          _dirty.add(id);
          rethrow;
        }
      }
      return true;
    } catch (e) {
      if (mounted && !_expired) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Answer not saved: ${_message(e)}'),
            action: SnackBarAction(label: 'Retry', onPressed: _save),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() {});
    }
  }

  Future<void> _confirmSubmission() async {
    if (_busy || _submissionConfirmation != null) return;
    if (_expired) {
      await _submit();
      return;
    }

    final navigator = Navigator.of(context, rootNavigator: true);
    final confirmation = DialogRoute<bool>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (context) => AlertDialog(
        title: const Text('Submit quiz?'),
        content: const Text('You cannot change your answers after submission.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep working'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    _submissionConfirmation = confirmation;
    final confirmed = await navigator.push(confirmation);
    _submissionConfirmation = null;
    if (mounted && (confirmed == true || _expired)) await _submit();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _debounce?.cancel();
      if (!_expired) {
        final saved = await _save();
        if (!saved && !_expired) return;
      }
      if (!mounted) return;
      await widget.client.rpc(
        'submit_attempt',
        params: {'p_attempt_id': widget.attemptId},
      );
      if (!mounted) return;
      _dirty.clear();
      _clock?.cancel();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _expired
                ? 'Time is up. Your attempt was submitted.'
                : 'Your attempt was submitted.',
          ),
        ),
      );
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Quiz attempt')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Scaffold(appBar: AppBar(), body: _AsyncError(_error!, _load));
    }
    if (_attempt['status'] != 'in_progress') {
      return Scaffold(
        appBar: AppBar(title: const Text('Quiz attempt')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.task_alt, size: 44),
                const SizedBox(height: 12),
                const Text('This attempt has already been submitted.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Back to quizzes'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final q = _questions[_index];
    final id = _id(q);
    final options = _rows(q['options']);
    final type = _text(q['question_type'] ?? q['type']);
    final selected = _answers[id];
    final remaining = _initialRemaining == null
        ? null
        : _initialRemaining! - _elapsed.elapsed;
    final seconds = remaining?.inSeconds.clamp(0, 2147483647);
    final clock = seconds == null
        ? '—'
        : '${(seconds ~/ 3600).toString().padLeft(2, '0')}:${((seconds % 3600) ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    return PopScope<bool>(
      canPop: !_busy && (_expired || (_dirty.isEmpty && _savingFuture == null)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) unawaited(_saveAndLeave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_text(_attempt['title'], 'Quiz attempt')),
          actions: [
            Center(
              child: Text(
                clock,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 20),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Question ${_index + 1} of ${_questions.length}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: (_index + 1) / _questions.length),
            const SizedBox(height: 22),
            Text(
              _text(q['statement'] ?? q['question_text'], 'Question'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 20),
            if (options.isNotEmpty)
              for (final option in options)
                if (type == 'multiple')
                  CheckboxListTile(
                    value:
                        selected is List &&
                        selected
                            .map((e) => e.toString())
                            .contains(_text(option['id'])),
                    title: Text(
                      _text(
                        option['option_text'] ??
                            option['text'] ??
                            option['label'],
                      ),
                    ),
                    onChanged: !_canEdit
                        ? null
                        : (checked) {
                            final values = selected is List
                                ? selected.map((e) => e.toString()).toList()
                                : <String>[];
                            final optionId = _text(option['id']);
                            if (checked == true) {
                              if (!values.contains(optionId)) {
                                values.add(optionId);
                              }
                            } else {
                              values.remove(optionId);
                            }
                            _change(id, values);
                          },
                  )
                else
                  CheckboxListTile(
                    value:
                        selected is List &&
                        selected.contains(_text(option['id'])),
                    title: Text(
                      _text(
                        option['option_text'] ??
                            option['text'] ??
                            option['label'],
                      ),
                    ),
                    onChanged: !_canEdit
                        ? null
                        : (checked) => _change(
                            id,
                            checked == true
                                ? [_text(option['id'])]
                                : <String>[],
                          ),
                  )
            else
              TextFormField(
                key: ValueKey('$id:$_textRevision'),
                initialValue: selected?.toString() ?? '',
                enabled: _canEdit,
                maxLength: 10000,
                maxLines: type == 'descriptive' ? 6 : 2,
                decoration: const InputDecoration(
                  labelText: 'Your answer',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                onChanged: (value) => _change(id, value),
              ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: !_canEdit
                      ? null
                      : () {
                          _textRevision++;
                          _change(id, null);
                        },
                  icon: const Icon(Icons.clear),
                  label: const Text('Clear answer'),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: !_canEdit
                      ? null
                      : () {
                          setState(() {
                            if (!_marked.add(id)) _marked.remove(id);
                            _dirty.add(id);
                          });
                          _save();
                        },
                  icon: Icon(
                    _marked.contains(id)
                        ? Icons.bookmark
                        : Icons.bookmark_border,
                  ),
                  label: const Text('Review'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _questions.length; i++)
                  OutlinedButton(
                    onPressed: () => setState(() => _index = i),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: i == _index
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                    ),
                    child: Text(
                      '${i + 1}${_marked.contains(_id(_questions[i])) ? ' •' : ''}',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('• Marked for review'),
            const SizedBox(height: 20),
            if (_expired)
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? 'Submitting…' : 'Submit expired attempt'),
              )
            else
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _index > 0 && !_busy
                        ? () => setState(() => _index--)
                        : null,
                    child: const Text('Previous'),
                  ),
                  const Spacer(),
                  if (_index < _questions.length - 1)
                    FilledButton(
                      onPressed: _busy ? null : () => setState(() => _index++),
                      child: const Text('Next'),
                    )
                  else
                    FilledButton(
                      onPressed: _busy ? null : _confirmSubmission,
                      child: Text(_busy ? 'Submitting…' : 'Submit quiz'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Published results only; pending/unpublished scores are not guessed locally.
class StudentResultsScreen extends StatefulWidget {
  const StudentResultsScreen({super.key});
  @override
  State<StudentResultsScreen> createState() => _StudentResultsScreenState();
}

class _StudentResultsScreenState extends State<StudentResultsScreen> {
  late Future<dynamic> _future;
  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = Future.wait<dynamic>([
      _db.rpc('published_results'),
      _db.rpc('pending_results'),
    ]);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _AsyncError(snapshot.error!, () => setState(_reload));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snapshot.data as List<dynamic>;
      final rows = _rows(data[0]);
      final pending = _rows(data[1]);
      return RefreshIndicator(
        onRefresh: () {
          setState(_reload);
          return _finishRefresh(_future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Results',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text('Your quiz results and evaluation status'),
            const SizedBox(height: 20),
            if (rows.isEmpty && pending.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: Text('No submitted results yet.')),
              ),
            for (final r in pending)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: const CircleAvatar(
                    child: Icon(Icons.hourglass_empty),
                  ),
                  title: Text(_text(r['title'], 'Quiz result')),
                  subtitle: Text(
                    '${r['status'] == 'pending_evaluation' ? 'Pending evaluation' : 'Awaiting result publication'} · ${_date(r['submitted_at'])}',
                  ),
                ),
              ),
            for (final r in rows)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: CircleAvatar(
                    child: Text('${_text(r['percentage'], '—')}%'),
                  ),
                  title: Text(
                    _text(r['title'] ?? r['quiz_title'], 'Quiz result'),
                  ),
                  subtitle: Text(
                    '${_text(r['obtained_marks'] ?? r['score'], '—')} / ${_text(r['total_marks'], '—')} marks · ${_date(r['submitted_at'] ?? r['created_at'])}\n${r['passed'] == true
                        ? 'Passed'
                        : r['passed'] == false
                        ? 'Not passed'
                        : 'Published'}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _ResultDetail(result: r),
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

class _ResultDetail extends StatefulWidget {
  const _ResultDetail({required this.result});
  final Map<String, dynamic> result;
  @override
  State<_ResultDetail> createState() => _ResultDetailState();
}

class _ResultDetailState extends State<_ResultDetail> {
  Future<dynamic>? review;

  Future<void> export() async {
    try {
      final r = widget.result;
      final pdf = pw.Document();
      pdf.addPage(
        pw.Page(
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Quiz result',
                style: pw.TextStyle(
                  fontSize: 24,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 16),
              pw.Text(_text(r['title'], 'Quiz')),
              pw.SizedBox(height: 10),
              pw.Text(
                'Score: ${_text(r['obtained_marks'])} / ${_text(r['total_marks'])}',
              ),
              pw.Text('Percentage: ${_text(r['percentage'])}%'),
              pw.Text(
                'Outcome: ${r['passed'] == true
                    ? 'Passed'
                    : r['passed'] == false
                    ? 'Not passed'
                    : 'Published'}',
              ),
              pw.Text('Submitted: ${_date(r['submitted_at'])}'),
            ],
          ),
        ),
      );
      await Printing.layoutPdf(onLayout: (_) => pdf.save());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not create the PDF. Please try again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    return Scaffold(
      appBar: AppBar(title: const Text('Result details')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            _text(r['title'], 'Quiz'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          Text(
            '${_text(r['obtained_marks'])} / ${_text(r['total_marks'])} marks · ${_text(r['percentage'])}%',
          ),
          Text(
            r['passed'] == true
                ? 'Passed'
                : r['passed'] == false
                ? 'Not passed'
                : 'Published',
          ),
          Text('Submitted ${_date(r['submitted_at'])}'),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: export,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Export PDF'),
              ),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    review = _db.rpc(
                      'review_result',
                      params: {'p_attempt_id': r['attempt_id']},
                    );
                  });
                },
                child: const Text('Review answers'),
              ),
            ],
          ),
          if (review != null)
            FutureBuilder<dynamic>(
              future: review,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(_message(snapshot.error!)),
                  );
                }
                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final questions = _rows(snapshot.data);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final q in questions)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _text(q['statement']),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Your answer: ${_reviewAnswer(q['answer'], q['options'])}',
                              ),
                              Text(
                                'Correct answer: ${_reviewAnswer(q['correct_answer'], q['options'])}',
                              ),
                              Text(
                                'Marks: ${_text(q['awarded_marks'], '—')} / ${_text(q['marks'], '—')}',
                              ),
                              if (_text(q['feedback']).isNotEmpty)
                                Text('Feedback: ${q['feedback']}'),
                              if (_text(q['explanation']).isNotEmpty)
                                Text('Explanation: ${q['explanation']}'),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

String _reviewAnswer(dynamic answer, dynamic options) {
  if (answer == null || answer == '' || answer is List && answer.isEmpty) {
    return 'No answer';
  }
  if (answer is List) {
    final labels = {
      for (final o in _rows(options)) _text(o['id']): _text(o['label']),
    };
    return answer.map((e) => labels[_text(e)] ?? _text(e)).join(', ');
  }
  return _text(answer);
}

/// Private in-app notifications. Pull to refresh and tap to mark as read.
class StudentNotificationsScreen extends StatefulWidget {
  const StudentNotificationsScreen({super.key});
  @override
  State<StudentNotificationsScreen> createState() =>
      _StudentNotificationsScreenState();
}

class _StudentNotificationsScreenState
    extends State<StudentNotificationsScreen> {
  late Future<dynamic> _future;
  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = _loadNotifications();
  }

  Future<PostgrestList> _loadNotifications() async {
    final user = _db.auth.currentUser;
    if (user == null) throw const AuthException('Please sign in again.');
    return _db
        .from('notifications')
        .select()
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .limit(100);
  }

  Future<void> _read(Map<String, dynamic> row) async {
    if (row['read_at'] != null || row['is_read'] == true) return;
    try {
      await _db
          .from('notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', row['id'])
          .isFilter('read_at', null);
      if (mounted) setState(_reload);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _AsyncError(snapshot.error!, () => setState(_reload));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final rows = _rows(snapshot.data);
      return RefreshIndicator(
        onRefresh: () {
          setState(_reload);
          return _finishRefresh(_future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Notifications',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text('Updates from your classes'),
            const SizedBox(height: 20),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: Text('You are all caught up.')),
              ),
            for (final r in rows)
              Card(
                child: ListTile(
                  onTap: () => _read(r),
                  leading: Icon(
                    r['is_read'] == true || r['read_at'] != null
                        ? Icons.notifications_none
                        : Icons.notifications_active_outlined,
                  ),
                  title: Text(_text(r['title'], 'Notification')),
                  subtitle: Text(
                    '${_text(r['body'] ?? r['message'])}\n${_date(r['created_at'])}',
                  ),
                  isThreeLine: true,
                  trailing: r['is_read'] == true || r['read_at'] != null
                      ? null
                      : const Icon(Icons.circle, size: 9),
                ),
              ),
          ],
        ),
      );
    },
  );
}
