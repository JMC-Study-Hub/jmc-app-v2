import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/plain_fixture_text.dart';
import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/preview_login_consent.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../accounts_repository/fixture_accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../accounts_session/connected_learner.dart';

part 'fixture_auth_pages.dart';
part 'session_login_form.dart';
part 'connected_lifecycle_page.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key, this.fixture, this.onContinue})
    : _sessionForm = null;

  const LoginPage.controlledLocal({Key? key, required Widget form})
    : this.session(key: key, form: form);

  const LoginPage.session({super.key, required Widget form})
    : _sessionForm = form,
      fixture = null,
      onContinue = null;

  final FixtureAuthFlow? fixture;
  final VoidCallback? onContinue;
  final Widget? _sessionForm;

  @override
  Widget build(BuildContext context) {
    if (_sessionForm case final form?) {
      return _AuthPage(title: 'Login', children: [form]);
    }
    return fixture == null
        ? _ordinaryLogin(context)
        : _FixtureLogin(fixture: fixture!, onContinue: onContinue);
  }

  Widget _ordinaryLogin(BuildContext context) => _AuthPage(
    title: 'Login',
    children: [
      const Text('Use your existing JMC Study Hub account to sign in.'),
      const Text('Sign-in is currently unavailable.'),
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
  const RegistrationPage({
    super.key,
    this.fromLogin = false,
    this.fixture,
    this.onLoginContinue,
  });

  final bool fromLogin;
  final FixtureAuthFlow? fixture;
  final VoidCallback? onLoginContinue;

  @override
  Widget build(BuildContext context) => fixture == null
      ? _ordinaryRegistration(context)
      : _FixtureRegistration(
          fixture: fixture!,
          fromLogin: fromLogin,
          onLoginContinue: onLoginContinue,
        );

  Widget _ordinaryRegistration(BuildContext context) => _AuthPage(
    title: 'Registration',
    children: [
      const Text(
        'Account creation will follow the existing JMC Study Hub registration process.',
      ),
      const Text('Registration is currently unavailable.'),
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
  const PasswordRecoveryPage({super.key, this.fixture});

  final FixtureAuthFlow? fixture;

  @override
  Widget build(BuildContext context) =>
      fixture == null ? _ordinaryRecovery : _FixtureRecovery(fixture: fixture!);

  static const _ordinaryRecovery = _AuthPage(
    title: 'Password recovery',
    children: [
      Text('Password recovery helps you regain access to an existing account.'),
      Text('Password recovery is currently unavailable.'),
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
      child: FocusTraversalGroup(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          children: [
            for (final child in children)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
          ],
        ),
      ),
    ),
  );
}
