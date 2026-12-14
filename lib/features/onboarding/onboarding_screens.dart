import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Administrative queues for account applications and changes in enrollment.
class AccountApprovalsScreen extends StatefulWidget {
  const AccountApprovalsScreen({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<AccountApprovalsScreen> createState() => _AccountApprovalsScreenState();
}

enum _Queue { accounts, enrollment }

class _AccountApprovalsScreenState extends State<AccountApprovalsScreen> {
  var _queue = _Queue.accounts;
  late Future<List<_Request>> _requests;
  final _submitting = <String>{};
  var _search = '';
  var _openingInvite = false;

  @override
  void initState() {
    super.initState();
    _requests = _loadRequests();
  }

  Future<List<_Request>> _loadRequests() async {
    final queue = _queue;
    final result = await widget.client.rpc(
      queue == _Queue.accounts
          ? 'list_registration_requests'
          : 'list_class_enrollment_requests',
    );
    return _rows(result).map((row) => _Request(row, queue)).toList();
  }

  Future<void> _refresh() async {
    setState(() {
      _requests = _loadRequests();
    });
    try {
      await _requests;
    } catch (_) {
      // The page shows the error and provides a retry action.
    }
  }

  Future<void> _review(_Request request, bool approve) async {
    if (_submitting.contains(request.id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approve ? 'Approve this request?' : 'Reject this request?'),
        content: Text(
          '${request.name} requested ${request.role.toLowerCase()}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(approve ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _submitting.contains(request.id)) {
      return;
    }

    setState(() => _submitting.add(request.id));
    final isAccount = request.queue == _Queue.accounts;
    try {
      await widget.client.rpc(
        isAccount ? 'review_registration' : 'review_class_enrollment',
        params: {
          if (isAccount)
            'p_profile_id': request.id
          else
            'p_request_id': request.id,
          if (isAccount) 'p_expected_role': request.requestedRole,
          if (isAccount) 'p_expected_class_id': request.classId,
          'p_approve': approve,
        },
      );
      if (!mounted) return;
      _showMessage(approve ? 'Request approved.' : 'Request rejected.');
      await _refresh();
    } catch (error) {
      if (mounted) {
        _showMessage(_safeMessage(error, 'Could not update this request.'));
        await _refresh();
      }
    } finally {
      if (mounted) setState(() => _submitting.remove(request.id));
    }
  }

  Future<void> _invite() async {
    if (_openingInvite) return;
    setState(() => _openingInvite = true);
    try {
      final message = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _InviteDialog(client: widget.client),
      );
      if (!mounted || message == null) return;
      _showMessage(message);
      await _refresh();
    } finally {
      if (mounted) setState(() => _openingInvite = false);
    }
  }

  void _showMessage(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      children: [
        _Header(
          title: 'Account requests',
          description: 'Review applications and class requests, or invite a student or teacher.',
          action: FilledButton.icon(
            onPressed: _openingInvite ? null : _invite,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add account'),
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final queue in _Queue.values)
              ChoiceChip(
                label: Text(
                  queue == _Queue.accounts
                      ? 'New accounts'
                      : 'Class enrollment',
                ),
                selected: _queue == queue,
                onSelected: (_) {
                  if (_queue == queue) return;
                  setState(() {
                    _queue = queue;
                    _requests = _loadRequests();
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          onChanged: (text) =>
              setState(() => _search = text.trim().toLowerCase()),
          decoration: const InputDecoration(
            labelText: 'Search requests',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 16),
        FutureBuilder<List<_Request>>(
          future: _requests,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return _Notice(
                icon: Icons.cloud_off_outlined,
                title: 'Requests unavailable',
                message: _safeMessage(
                  snapshot.error!,
                  'Could not load requests.',
                ),
                retry: _refresh,
              );
            }
            final requests = snapshot.requireData;
            if (requests.isEmpty) {
              return _Notice(
                icon: Icons.mark_email_read_outlined,
                title: 'No pending requests',
                message: _queue == _Queue.accounts
                    ? 'Verified signups and invitations awaiting a decision appear here.'
                    : 'Class requests appear here when a student submits one.',
              );
            }
            final matches = requests
                .where((item) => item.searchText.contains(_search))
                .toList();
            if (matches.isEmpty) {
              return const _Notice(
                icon: Icons.search_off_rounded,
                title: 'No matching requests',
                message: 'Try another name, email, class, or role.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${matches.length} awaiting review',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                for (final request in matches)
                  _RequestCard(
                    request: request,
                    busy: _submitting.contains(request.id),
                    approve: () => _review(request, true),
                    reject: () => _review(request, false),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

class _Request {
  _Request(Map<String, dynamic> data, this.queue)
    : id =
          data[queue == _Queue.accounts ? 'profile_id' : 'request_id']
              as String,
      name = _text(data['full_name'], 'Applicant'),
      email = _text(data['email'], 'No email'),
      requestedRole = data['requested_role'] as String?,
      classId =
          data[queue == _Queue.accounts ? 'requested_class_id' : 'class_id']
              as String?,
      needsEmailVerification = data['email_verified'] == false,
      role = queue == _Queue.enrollment
          ? 'Class enrollment'
          : data['requested_role'] == 'teacher'
          ? 'Teacher access'
          : 'Student access',
      classLabel = _classLabel(data['class_name'], data['class_section']),
      submittedAt = DateTime.tryParse(_text(data['submitted_at']));

  final _Queue queue;
  final String id;
  final String name;
  final String email;
  final String? requestedRole;
  final String? classId;
  final bool needsEmailVerification;
  final String role;
  final String classLabel;
  final DateTime? submittedAt;

  String get searchText => '$name $email $role $classLabel'.toLowerCase();
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.busy,
    required this.approve,
    required this.reject,
  });

  final _Request request;
  final bool busy;
  final VoidCallback approve;
  final VoidCallback reject;

  @override
  Widget build(BuildContext context) {
    final date = request.submittedAt;
    final details = [
      request.role,
      if (request.classLabel.isNotEmpty) request.classLabel,
      if (request.needsEmailVerification) 'Email verification pending',
      if (date != null)
        MaterialLocalizations.of(context).formatMediumDate(date.toLocal()),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CircleAvatar(child: Icon(Icons.person_outline_rounded)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(request.email),
                      Text(details.join(' · ')),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (busy)
              const LinearProgressIndicator()
            else
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: reject,
                      child: const Text('Reject'),
                    ),
                    FilledButton.icon(
                      onPressed: approve,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Approve'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog({required this.client});

  final SupabaseClient client;

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  late Future<List<Map<String, dynamic>>> _classes;
  var _role = 'student';
  var _classId = '';
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _classes = _loadClasses();
  }

  Future<List<Map<String, dynamic>>> _loadClasses() async => _rows(
    await widget.client.from('classes').select('id,name,section').order('name'),
  );

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await widget.client.functions.invoke(
        'admin-create-user',
        body: {
          'full_name': _name.text.trim(),
          'email': _email.text.trim(),
          'role': _role,
          'class_id': _role == 'student' && _classId.isNotEmpty
              ? _classId
              : null,
          'phone': _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        },
      );
      if (!mounted) return;
      final data = _row(response.data);
      switch (data['status']) {
        case 'invited':
          Navigator.pop(context, 'Invitation sent.');
        case 'approval_pending':
          Navigator.pop(
            context,
            _text(
              data['message'],
              'Invitation sent. Review the account in the requests list.',
            ),
          );
        default:
          setState(() => _error = 'The invitation could not be confirmed.');
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _safeMessage(error, 'Could not send the invitation.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Invite a student or teacher'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'The recipient will receive an email to set up their account.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  enabled: !_busy,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Full name'),
                  validator: (value) {
                    final name = value?.trim() ?? '';
                    final characters = name.runes.length;
                    return characters < 2 || characters > 100
                        ? 'Enter a full name between 2 and 100 characters.'
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email address'),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    return email.length > 254 ||
                            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(email)
                        ? 'Enter a valid email address.'
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  enabled: !_busy,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone (optional)',
                  ),
                  validator: (value) {
                    final phone = value?.trim() ?? '';
                    final digits = RegExp(r'\d').allMatches(phone).length;
                    return phone.isNotEmpty &&
                            (phone.length > 32 ||
                                digits < 7 ||
                                digits > 15 ||
                                !RegExp(r'^\+?[0-9(). \-]+$').hasMatch(phone))
                        ? 'Enter a valid phone number.'
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _role,
                  decoration: const InputDecoration(labelText: 'Account role'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('Student')),
                    DropdownMenuItem(value: 'teacher', child: Text('Teacher')),
                  ],
                  onChanged: _busy
                      ? null
                      : (role) => setState(() {
                          _role = role ?? 'student';
                          if (_role == 'teacher') _classId = '';
                        }),
                ),
                if (_role == 'student') ...[
                  const SizedBox(height: 12),
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: _classes,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator();
                      }
                      if (snapshot.hasError) {
                        return TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _classes = _loadClasses();
                                }),
                          child: const Text('Retry loading optional class'),
                        );
                      }
                      final classes = snapshot.requireData;
                      return DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue:
                            classes.any((item) => item['id'] == _classId)
                            ? _classId
                            : '',
                        decoration: const InputDecoration(
                          labelText: 'Initial class',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Assign later'),
                          ),
                          for (final item in classes)
                            DropdownMenuItem(
                              value: item['id'] as String,
                              child: Text(
                                _classLabel(item['name'], item['section']),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _classId = value ?? ''),
                      );
                    },
                  ),
                ],
                if (_error case final error?) ...[
                  const SizedBox(height: 12),
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.mail_outline_rounded),
          label: Text(_busy ? 'Sending…' : 'Send invitation'),
        ),
      ],
    ),
  );
}

/// Read-only, course-specific rosters backed by the current assignment.
class TeacherRosterScreen extends StatefulWidget {
  const TeacherRosterScreen({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<TeacherRosterScreen> createState() => _TeacherRosterScreenState();
}

class _TeacherRosterScreenState extends State<TeacherRosterScreen> {
  late Future<List<_TeachingGroup>> _groups;
  _TeachingGroup? _selected;
  Future<List<Map<String, dynamic>>>? _roster;
  var _search = '';

  @override
  void initState() {
    super.initState();
    _groups = _loadGroups();
  }

  Future<List<_TeachingGroup>> _loadGroups() async {
    final teacherId = widget.client.auth.currentUser?.id;
    if (teacherId == null) return [];
    final result = await widget.client
        .from('teacher_assignments')
        .select('class_id,subject_id,classes(name,section),subjects(name,code)')
        .eq('teacher_id', teacherId);
    final groups = _rows(result).map(_TeachingGroup.new).toList();
    groups.sort((a, b) => a.label.compareTo(b.label));
    return groups;
  }

  Future<List<Map<String, dynamic>>> _loadRoster(_TeachingGroup group) async =>
      _rows(
        await widget.client.rpc(
          'list_teacher_roster',
          params: {
            'p_class_id': group.classId,
            'p_subject_id': group.subjectId,
          },
        ),
      );

  Future<void> _refresh() async {
    final request = _loadGroups();
    setState(() {
      _groups = request;
    });
    try {
      final groups = await request;
      if (!mounted || request != _groups) return;
      final group = groups
          .where((group) => group.key == _selected?.key)
          .firstOrNull;
      setState(() {
        _selected = group;
        _roster = group == null ? null : _loadRoster(group);
      });
    } catch (_) {
      // The page shows the error and provides a retry action.
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      children: [
        const _Header(
          title: 'Course students',
          description: 'Choose one of your teaching assignments to see its enrolled students.',
        ),
        const SizedBox(height: 24),
        FutureBuilder<List<_TeachingGroup>>(
          future: _groups,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return _Notice(
                icon: Icons.cloud_off_outlined,
                title: 'Assignments unavailable',
                message: _safeMessage(
                  snapshot.error!,
                  'Could not load your teaching assignments.',
                ),
                retry: _refresh,
              );
            }
            final groups = snapshot.requireData;
            if (groups.isEmpty) {
              return const _Notice(
                icon: Icons.school_outlined,
                title: 'No teaching assignments',
                message:
                    'An administrator must assign you to a subject and class.',
              );
            }
            final group = _selected;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey(group?.key),
                  isExpanded: true,
                  initialValue: groups.any((item) => item.key == group?.key)
                      ? group!.key
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Subject and class',
                  ),
                  items: [
                    for (final item in groups)
                      DropdownMenuItem(
                        value: item.key,
                        child: Text(
                          item.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (key) {
                    final item = groups
                        .where((item) => item.key == key)
                        .firstOrNull;
                    if (item == null) return;
                    setState(() {
                      _selected = item;
                      _roster = _loadRoster(item);
                      _search = '';
                    });
                  },
                ),
                if (group != null) ...[
                  const SizedBox(height: 16),
                  TextField(
                    key: ValueKey('search/${group.key}'),
                    onChanged: (value) =>
                        setState(() => _search = value.trim().toLowerCase()),
                    decoration: const InputDecoration(
                      labelText: 'Search students',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _rosterContent(group),
                ],
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _rosterContent(
    _TeachingGroup group,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    key: ValueKey(group.key),
    future: _roster,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError) {
        return _Notice(
          icon: Icons.cloud_off_outlined,
          title: 'Roster unavailable',
          message: _safeMessage(snapshot.error!, 'Could not load this roster.'),
          retry: () => setState(() {
            _roster = _loadRoster(group);
          }),
        );
      }
      final students = snapshot.requireData;
      if (students.isEmpty) {
        return const _Notice(
          icon: Icons.groups_outlined,
          title: 'No students enrolled',
          message: 'Approved students appear after enrollment in this class.',
        );
      }
      final matches = students.where((student) {
        final searchText =
            '${_text(student['full_name'])} ${_text(student['email'])}';
        return searchText.toLowerCase().contains(_search);
      }).toList();
      if (matches.isEmpty) {
        return const _Notice(
          icon: Icons.search_off_rounded,
          title: 'No matching students',
          message: 'Try another name or email.',
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${matches.length} ${matches.length == 1 ? 'student' : 'students'}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final student in matches)
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.person_outline_rounded),
                ),
                title: Text(_text(student['full_name'], 'Student')),
                subtitle: Text(_text(student['email'], 'No email')),
              ),
            ),
        ],
      );
    },
  );
}

class _TeachingGroup {
  _TeachingGroup(Map<String, dynamic> json)
    : classId = json['class_id'] as String,
      subjectId = json['subject_id'] as String,
      label = _label(_row(json['classes']), _row(json['subjects']));

  final String classId;
  final String subjectId;
  final String label;

  String get key => '$classId/$subjectId';

  static String _label(
    Map<String, dynamic> classroom,
    Map<String, dynamic> subject,
  ) {
    final code = _text(subject['code']);
    final name = _text(subject['name'], 'Subject');
    final classroomName = _classLabel(classroom['name'], classroom['section']);
    return [
      code.isEmpty ? name : '$name ($code)',
      classroomName,
    ].where((part) => part.isNotEmpty).join(' · ');
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.description, this.action});

  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 16,
    runSpacing: 16,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 510),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(description),
          ],
        ),
      ),
      ?action,
    ],
  );
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.message,
    this.retry,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary, size: 32),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center),
          if (retry != null)
            TextButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

List<Map<String, dynamic>> _rows(dynamic value) {
  if (value is! List) throw const FormatException('Expected a list.');
  return value.map(_row).toList();
}

Map<String, dynamic> _row(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

String _text(Object? value, [String fallback = '']) {
  final text = value is String ? value.trim() : '';
  return text.isEmpty ? fallback : text;
}

String _classLabel(Object? name, Object? section) =>
    [_text(name), _text(section)].where((part) => part.isNotEmpty).join(' · ');

String _safeMessage(Object error, String fallback) {
  if (error is FunctionException) {
    if (error.status == 404) return 'The invitation service is not deployed.';
    if (_row(error.details)['error'] case final String message
        when message.isNotEmpty) {
      return message;
    }
  }
  if (error is PostgrestException &&
      (error.code == 'PGRST202' || error.code == '42883')) {
    return 'The account and roster features have not been set up in the database.';
  }
  return fallback;
}
