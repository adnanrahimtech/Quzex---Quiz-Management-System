import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RegistrationClass {
  const RegistrationClass(this.id, this.name, this.section);

  factory RegistrationClass.fromRow(Map<String, dynamic> row) =>
      RegistrationClass(
        row['id'] as String,
        row['name'] as String,
        row['section'] as String? ?? '',
      );

  final String id;
  final String name;
  final String section;

  String get label => section.trim().isEmpty ? name : '$name · $section';
}

Future<List<RegistrationClass>> loadRegistrationClasses(
  SupabaseClient client,
) async {
  final rows = await client.rpc('list_registration_classes') as List<dynamic>;
  return [
    for (final row in rows)
      RegistrationClass.fromRow(Map<String, dynamic>.from(row as Map)),
  ];
}

class PendingAccountScreen extends StatefulWidget {
  const PendingAccountScreen({
    super.key,
    required this.client,
    required this.status,
    required this.onCheckStatus,
  });

  final SupabaseClient client;
  final String status;
  final VoidCallback onCheckStatus;

  @override
  State<PendingAccountScreen> createState() => _PendingAccountScreenState();
}

class _PendingAccountScreenState extends State<PendingAccountScreen> {
  late Future<_PendingRegistration> registration = _load();
  String? selection;
  bool saving = false;

  bool get rejected => widget.status == 'rejected';

  Future<_PendingRegistration> _load() async {
    final rows = await widget.client.rpc('my_registration') as List<dynamic>;
    final row = rows.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(rows.first as Map);
    final isStudent = row['requested_role'] == 'student';
    final classes = isStudent && !rejected
        ? await loadRegistrationClasses(widget.client)
        : <RegistrationClass>[];
    return _PendingRegistration(
      requestedRole: row['requested_role'] as String?,
      requestedClassId: row['requested_class_id'] as String?,
      classes: classes,
    );
  }

  Future<void> _saveClass(String id) async {
    setState(() => saving = true);
    try {
      await widget.client.rpc(
        'request_student_class',
        params: {'p_class_id': id},
      );
      if (!mounted) return;
      setState(() {
        selection = null;
        registration = _load();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your class request was saved.')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save your class request. Check your status and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Account access')),
      body: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        foregroundColor: theme.colorScheme.onPrimaryContainer,
                        child: Icon(
                          rejected
                              ? Icons.cancel_outlined
                              : Icons.hourglass_top,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      rejected
                          ? 'Account request declined'
                          : 'Approval pending',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      rejected
                          ? 'Contact your institution’s administrator if you '
                                'have questions about this decision.'
                          : 'Your institution’s administrator will review your '
                                'request before you can use the app.',
                      style: theme.textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 20),
                    FutureBuilder<_PendingRegistration>(
                      future: registration,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return const Text(
                            'Registration details are unavailable. Check your '
                            'connection and select Check status.',
                          );
                        }
                        final request = snapshot.requireData;
                        final selected = selection ?? request.requestedClassId;
                        final selectedClassExists = request.classes.any(
                          (item) => item.id == selected,
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (request.requestedRole case final role?)
                              Text(
                                role == 'teacher'
                                    ? 'Requested role: Teacher'
                                    : 'Requested role: Student',
                                style: theme.textTheme.titleSmall,
                              ),
                            if (!rejected &&
                                request.requestedRole == 'student') ...[
                              const SizedBox(height: 16),
                              if (request.classes.isEmpty)
                                const Text(
                                  'Your administrator can assign a class '
                                  'when reviewing your account.',
                                )
                              else ...[
                                DropdownButtonFormField<String>(
                                  key: ValueKey(request.requestedClassId),
                                  initialValue: selectedClassExists
                                      ? selected
                                      : null,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Requested class',
                                  ),
                                  items: [
                                    for (final item in request.classes)
                                      DropdownMenuItem(
                                        value: item.id,
                                        child: Text(
                                          item.label,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: saving
                                      ? null
                                      : (value) =>
                                            setState(() => selection = value),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed:
                                      saving ||
                                          selected == null ||
                                          selected == request.requestedClassId
                                      ? null
                                      : () => _saveClass(selected),
                                  child: Text(
                                    saving ? 'Saving…' : 'Save class request',
                                  ),
                                ),
                              ],
                            ],
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: saving ? null : widget.onCheckStatus,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Check status'),
                    ),
                    TextButton(
                      onPressed: saving ? null : widget.client.auth.signOut,
                      child: const Text('Sign out'),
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
}

class _PendingRegistration {
  const _PendingRegistration({
    required this.requestedRole,
    required this.requestedClassId,
    required this.classes,
  });

  final String? requestedRole;
  final String? requestedClassId;
  final List<RegistrationClass> classes;
}
