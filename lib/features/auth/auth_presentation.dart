// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) => _AuthPage(
    title: 'Login',
    children: [
      const Text('Use your existing JMC Study Hub account to sign in.'),
      const Text('Authentication is unavailable in this development fixture.'),
      const _CredentialPlaceholder(label: 'Account credentials'),
      const _CredentialPlaceholder(label: 'Password'),
      const FilledButton(onPressed: null, child: Text('Sign in')),
      const OutlinedButton(onPressed: null, child: Text('Sign in with Google')),
      TextButton(
        onPressed: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const RegistrationPage(fromLogin: true),
          ),
        ),
        child: const Text('Register'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => const PasswordRecoveryPage()),
        ),
        child: const Text('Forgot password?'),
      ),
    ],
  );
}

class RegistrationPage extends StatelessWidget {
  const RegistrationPage({super.key, this.fromLogin = false});

  final bool fromLogin;

  @override
  Widget build(BuildContext context) => _AuthPage(
    title: 'Registration',
    children: [
      const Text(
        'Account creation will follow the existing JMC Study Hub registration process.',
      ),
      const Text('Registration is unavailable in this development fixture.'),
      const FilledButton(onPressed: null, child: Text('Create account')),
      TextButton(
        onPressed: () {
          final navigator = Navigator.of(context);
          if (fromLogin) {
            navigator.pop();
          } else {
            navigator.pushReplacement<void, void>(
              MaterialPageRoute<void>(builder: (_) => const LoginPage()),
            );
          }
        },
        child: const Text('Back to Login'),
      ),
    ],
  );
}

class PasswordRecoveryPage extends StatelessWidget {
  const PasswordRecoveryPage({super.key});

  @override
  Widget build(BuildContext context) => const _AuthPage(
    title: 'Password recovery',
    children: [
      Text('Password recovery helps you regain access to an existing account.'),
      Text('Password recovery is unavailable in this development fixture.'),
      FilledButton(onPressed: null, child: Text('Recover password')),
    ],
  );
}

class _CredentialPlaceholder extends StatelessWidget {
  const _CredentialPlaceholder({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      enabled: false,
      border: const OutlineInputBorder(),
      labelText: label,
    ),
    child: const Text('Unavailable'),
  );
}

class _AuthPage extends StatelessWidget {
  const _AuthPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
        ],
      ),
    ),
  );
}
