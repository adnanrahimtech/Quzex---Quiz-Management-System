import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../authentication/pending_account_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.client,
    required this.profile,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onNameChanged,
    required this.onChangePassword,
  });

  final SupabaseClient client;
  final Map<String, dynamic> profile;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final ValueChanged<String> onNameChanged;
  final VoidCallback onChangePassword;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(
    text: widget.profile['full_name'] as String? ?? '',
  );
  final phone = TextEditingController();
  final bio = TextEditingController();
  late Future<void> details = _loadDetails();
  late Future<List<String>> academics = _loadAcademics();
  late Future<List<Map<String, dynamic>>> classRequests = _loadClassRequests();
  bool saving = false;
  bool sendingClassRequest = false;

  String get id => widget.profile['id'] as String;
  String get role => widget.profile['role'] as String;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    bio.dispose();
    super.dispose();
  }

  Future<void> _loadDetails() async {
    final values = await widget.client
        .from('profile_details')
        .select('phone,bio')
        .eq('profile_id', id)
        .maybeSingle();
    if (!mounted) return;
    phone.text = values?['phone'] as String? ?? '';
    bio.text = values?['bio'] as String? ?? '';
  }

  String _classLabel(dynamic value) {
    final entry = value as Map<String, dynamic>?;
    final section = entry?['section'] as String? ?? '';
    final name = entry?['name'] as String? ?? 'Class';
    return section.trim().isEmpty ? name : '$name · $section';
  }

  String _courseLabel(Map<String, dynamic> row) {
    final subject = (row['subjects'] as Map?)?['name'] ?? 'Course';
    final schoolClass = _classLabel(row['classes']);
    return '$subject · $schoolClass';
  }

  Future<List<String>> _loadAcademics() async {
    if (role == 'student') {
      final rows = await widget.client.rpc('list_my_enrollments') as List;
      return [for (final row in rows) _requestClassLabel(row as Map)]..sort();
    }
    if (role == 'teacher') {
      final rows = await widget.client
          .from('teacher_assignments')
          .select('classes(name,section),subjects(name)')
          .eq('teacher_id', id);
      return rows.map(_courseLabel).toList()..sort();
    }
    return const [];
  }

  String _requestClassLabel(Map row) => _classLabel(<String, dynamic>{
    'name': row['class_name'],
    'section': row['class_section'],
  });

  Future<List<Map<String, dynamic>>> _loadClassRequests() async {
    final rows = await widget.client.rpc('list_my_class_requests') as List;
    return [for (final row in rows) Map<String, dynamic>.from(row as Map)];
  }

  Future<void> _requestClass() async {
    if (sendingClassRequest) return;
    setState(() => sendingClassRequest = true);
    try {
      final options = await loadRegistrationClasses(widget.client);
      if (!mounted) return;
      if (options.isEmpty) {
        _message('There are no classes available to request.');
        return;
      }
      String? selected;
      final classId = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Request a class'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Your administrator will review the request. Your current '
                    'enrollments will stay in place.',
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Class'),
                    items: [
                      for (final item in options)
                        DropdownMenuItem(
                          value: item.id,
                          child: Text(
                            item.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => selected = value),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selected == null
                    ? null
                    : () => Navigator.of(dialogContext).pop(selected),
                child: const Text('Send request'),
              ),
            ],
          ),
        ),
      );
      if (classId == null || !mounted) return;
      await widget.client.rpc(
        'request_student_class',
        params: {'p_class_id': classId},
      );
      if (!mounted) return;
      setState(() {
        classRequests = _loadClassRequests();
      });
      _message('Class request sent for approval.');
    } on PostgrestException catch (error) {
      if (!mounted) return;
      _message(
        error.code == '23505' ? 'A request for this class already exists.' : 'Could not request this class. Check your enrollments and try again.',
      );
    } catch (_) {
      if (mounted) _message('Could not load or request a class. Try again.');
    } finally {
      if (mounted) setState(() => sendingClassRequest = false);
    }
  }

  String? _validatePhone(String? input) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return null;
    final digits = value.replaceAll(RegExp(r'\D'), '').length;
    return RegExp(r'^\+?[0-9 ().-]+$').hasMatch(value) &&
            digits >= 7 &&
            digits <= 15
        ? null
        : 'Enter a phone number with 7–15 digits.';
  }

  Future<void> _save() async {
    if (saving || !form.currentState!.validate()) return;
    final fullName = name.text.trim();
    setState(() => saving = true);
    try {
      await widget.client.rpc(
        'update_my_profile',
        params: {
          'p_full_name': fullName,
          'p_phone': phone.text.trim(),
          'p_bio': bio.text.trim(),
        },
      );
      if (!mounted) return;
      widget.onNameChanged(fullName);
      _message('Profile saved.');
    } catch (_) {
      if (mounted) _message('Could not save your profile. Please try again.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final storedName = (widget.profile['full_name'] as String? ?? '').trim();
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  foregroundColor: theme.colorScheme.onPrimaryContainer,
                  child: const Icon(Icons.person_outline),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        storedName.isEmpty ? 'Your profile' : storedName,
                        style: theme.textTheme.headlineSmall,
                      ),
                      Text(widget.profile['email'] as String? ?? ''),
                      const SizedBox(height: 6),
                      Text(
                        switch (role) {
                          'admin' => 'Administrator',
                          'teacher' => 'Teacher',
                          _ => 'Student',
                        },
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _ProfilePanel(
              title: 'Personal details',
              child: FutureBuilder<void>(
                future: details,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Could not load your personal details.'),
                        TextButton(
                          onPressed: () => setState(() {
                            details = _loadDetails();
                          }),
                          child: const Text('Retry'),
                        ),
                      ],
                    );
                  }
                  return Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: name,
                          enabled: !saving,
                          maxLength: 100,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Full name',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                          validator: (value) =>
                              (value ?? '').trim().runes.length < 2
                              ? 'Enter your full name.'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: phone,
                          enabled: !saving,
                          maxLength: 32,
                          keyboardType: TextInputType.phone,
                          autofillHints: const [AutofillHints.telephoneNumber],
                          decoration: const InputDecoration(
                            labelText: 'Phone number (optional)',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                          validator: _validatePhone,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: bio,
                          enabled: !saving,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 400,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'About you (optional)',
                            hintText:
                                'For example, your department or interests',
                            alignLabelWithHint: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: saving ? null : _save,
                          child: Text(saving ? 'Saving…' : 'Save profile'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (role != 'admin')
              _ProfilePanel(
                title: role == 'teacher' ? 'Assigned courses' : 'My classes',
                child: FutureBuilder<List<String>>(
                  future: academics,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (snapshot.hasError) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Could not load your academic assignments.',
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              academics = _loadAcademics();
                            }),
                            child: const Text('Retry'),
                          ),
                        ],
                      );
                    }
                    final items = snapshot.requireData;
                    if (items.isEmpty) {
                      return Text(
                        role == 'teacher'
                            ? 'An administrator can assign your courses.'
                            : 'No class enrollments yet.',
                      );
                    }
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in items)
                          Chip(
                            avatar: const Icon(Icons.school_outlined, size: 18),
                            label: Text(item),
                          ),
                      ],
                    );
                  },
                ),
              ),
            if (role == 'student')
              _ProfilePanel(
                title: 'Class requests',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: classRequests,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return const Text(
                            'Could not load your class requests.',
                          );
                        }
                        final rows = snapshot.requireData;
                        if (rows.isEmpty) {
                          return const Text('No class requests yet.');
                        }
                        return Column(
                          children: [
                            for (final row in rows)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.school_outlined),
                                title: Text(_requestClassLabel(row)),
                                subtitle: Text(switch (row['review_status']) {
                                  'approved' => 'Approved',
                                  'rejected' => 'Declined',
                                  _ => 'Awaiting approval',
                                }),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: sendingClassRequest ? null : _requestClass,
                          icon: const Icon(Icons.add),
                          label: Text(
                            sendingClassRequest
                                ? 'Please wait…'
                                : 'Request a class',
                          ),
                        ),
                        TextButton.icon(
                          onPressed: sendingClassRequest
                              ? null
                              : () => setState(() {
                                  academics = _loadAcademics();
                                  classRequests = _loadClassRequests();
                                }),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Refresh'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            _ProfilePanel(
              title: 'Appearance',
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ],
                selected: {widget.themeMode},
                onSelectionChanged: (value) =>
                    widget.onThemeChanged(value.first),
              ),
            ),
            _ProfilePanel(
              title: 'Account security',
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.onChangePassword,
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('Set or change password'),
                  ),
                  TextButton.icon(
                    onPressed: widget.client.auth.signOut,
                    icon: const Icon(Icons.logout),
                    label: const Text('Sign out'),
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

class _ProfilePanel extends StatelessWidget {
  const _ProfilePanel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}
