import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.client});
  final SupabaseClient? client;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  String? requestedRole;
  bool register = false, loading = false, obscure = true;

  SupabaseClient get client => widget.client ?? Supabase.instance.client;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  String? validatePassword(String? value) {
    final entered = value ?? '';
    if (!register) return entered.isEmpty ? 'Enter your password.' : null;
    if (entered.length < 8) return 'Use at least 8 characters.';
    if (!RegExp(r'[A-Za-z]').hasMatch(entered) ||
        !RegExp(r'[0-9]').hasMatch(entered)) {
      return 'Include a letter and a number.';
    }
    return null;
  }

  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> submit() async {
    if (loading || !form.currentState!.validate()) return;
    final address = email.text.trim();
    final enteredPassword = password.text;
    final registrationData = {
      'full_name': name.text.trim(),
      'requested_role': requestedRole,
    };
    setState(() => loading = true);
    try {
      final auth = client.auth;
      if (register) {
        final ready = await client.rpc('account_signup_ready');
        if (ready != true) {
          if (mounted) message('Account requests are currently unavailable.');
          return;
        }
        final response = await auth.signUp(
          email: address,
          password: enteredPassword,
          data: registrationData,
        );
        if (mounted && response.session == null) {
          setState(() => register = false);
          password.clear();
          message(
            'Verify your email, then sign in to check your approval status.',
          );
        }
      } else {
        await auth.signInWithPassword(
          email: address,
          password: enteredPassword,
        );
      }
    } on AuthException catch (e) {
      if (mounted) message(e.message);
    } on PostgrestException {
      if (mounted) {
        message(
          'Account requests are unavailable. Ask your administrator to check '
          'the registration setup.',
        );
      }
    } catch (_) {
      if (mounted) {
        message('Unable to connect. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> reset() async {
    if (loading) return;
    final address = email.text.trim();
    if (!_validEmail(address)) {
      message('Enter your email address first.');
      return;
    }
    setState(() => loading = true);
    try {
      await client.auth.resetPasswordForEmail(address);
      if (mounted) {
        message('If an account exists, a password reset email has been sent.');
      }
    } catch (_) {
      if (mounted) message('Could not send the reset email. Try again.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  bool _validEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Form(
                key: form,
                canPop: !register && !loading,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop && register && !loading) {
                    setState(() => register = false);
                  }
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.school_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      register ? 'Request an account' : 'Welcome back.',
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      register
                          ? 'Choose how you will use the app. An administrator '
                                'will review your request after email verification.'
                          : 'Sign in to your Quiz Management System account.',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 32),
                    if (register) ...[
                      TextFormField(
                        controller: name,
                        enabled: !loading,
                        maxLength: 100,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Full name',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: (v) => (v ?? '').trim().runes.length < 2
                            ? 'Enter your name.'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: requestedRole,
                        decoration: const InputDecoration(
                          labelText: 'Requested role',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'student',
                            child: Text('Student'),
                          ),
                          DropdownMenuItem(
                            value: 'teacher',
                            child: Text('Teacher'),
                          ),
                        ],
                        onChanged: loading
                            ? null
                            : (value) => setState(() => requestedRole = value),
                        validator: (value) =>
                            value == null ? 'Choose Student or Teacher.' : null,
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: email,
                      enabled: !loading,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.mail_outline),
                      ),
                      validator: (v) => _validEmail((v ?? '').trim())
                          ? null
                          : 'Enter a valid email address.',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: password,
                      enabled: !loading,
                      obscureText: obscure,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => obscure = !obscure),
                          icon: Icon(
                            obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          tooltip: obscure ? 'Show password' : 'Hide password',
                        ),
                      ),
                      validator: validatePassword,
                    ),
                    if (!register)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: loading ? null : reset,
                          child: const Text('Forgot password?'),
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: loading ? null : submit,
                      child: Text(
                        loading
                            ? 'Please wait…'
                            : register
                            ? 'Request account'
                            : 'Sign in',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: loading
                          ? null
                          : () => setState(() => register = !register),
                      child: Text(
                        register
                            ? 'Already have an account? Sign in'
                            : 'Create an account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
