import 'dart:async';
import 'dart:convert' show utf8;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;

import '../../shared/jmc_theme.dart';
import '../../shared/jmc_logo.dart';
import '../accounts_contract/google_legal_notice.dart';

import '../../shared/plain_fixture_text.dart';
import '../../shared/rich_content.dart' show richContentPlainText;
import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/preview_login_consent.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../accounts_local/controlled_accounts_repository.dart'
    show ControlledAccountsRepository;
import '../accounts_repository/fixture_accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../accounts_session/connected_learner.dart';
import 'google_authentication.dart';

part 'fixture_auth_pages.dart';
part 'session_login_form.dart';
part 'connected_lifecycle_page.dart';
part 'google_auth_form.dart';

Widget _registrationNameField(
  String label, {
  TextEditingController? controller,
  bool enabled = true,
  FormFieldValidator<String>? validator,
  ValueChanged<String>? onChanged,
  String? errorText,
}) => TextFormField(
  controller: controller,
  enabled: enabled,
  autocorrect: false,
  enableSuggestions: false,
  enableIMEPersonalizedLearning: false,
  textInputAction: TextInputAction.next,
  textCapitalization: TextCapitalization.words,
  validator: validator,
  forceErrorText: errorText,
  onChanged: onChanged,
  decoration: InputDecoration(labelText: label),
);

Widget _passwordVisibility({
  required bool visible,
  required String label,
  required VoidCallback? onPressed,
}) => IconButton(
  tooltip: visible ? 'Hide $label' : 'Show $label',
  onPressed: onPressed,
  icon: Icon(
    visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
  ),
);

class _ReviewAccountTerms extends StatelessWidget {
  const _ReviewAccountTerms({
    required this.field,
    this.enabled = true,
    this.openPreviewTerms,
    this.showAll = false,
  });

  final ConsentField field;
  final bool enabled;
  final Future<bool> Function()? openPreviewTerms;
  final bool showAll;

  @override
  Widget build(BuildContext context) {
    final preview = previewTerms(field);
    final text =
        (plainFixtureText(field.html, localReading: true) ??
                preview?.text ??
                '')
            .trim();
    final details = text.isNotEmpty && text != field.title.trim();
    if ((!showAll && field.name != 'terms_conditions') ||
        (!details && preview == null)) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        onPressed: enabled
            ? () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  scrollable: true,
                  title: Text(field.title),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (details) SelectableText(text),
                      if (preview != null)
                        if (openPreviewTerms case final open?)
                          TextButton(
                            onPressed: () async {
                              final opened = await open();
                              if (!opened && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'The Terms of Service link could not be opened.',
                                    ),
                                  ),
                                );
                              }
                            },
                            child: Text(preview.linkLabel),
                          )
                        else
                          const SelectableText(previewTermsUrl),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              )
            : null,
        child: Text(
          field.name == 'terms_conditions'
              ? 'Review terms and conditions'
              : 'Review ${field.title}',
        ),
      ),
    );
  }
}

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
      return _AuthPage(title: 'Login', branded: true, children: [form]);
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
  const _AuthPage({
    super.key,
    required this.title,
    required this.children,
    this.branded = false,
  });

  final String title;
  final List<Widget> children;
  final bool branded;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: branded
          ? [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Image.asset(
                  jmcLogoAsset,
                  width: 92,
                  fit: BoxFit.contain,
                ),
              ),
            ]
          : null,
    ),
    body: SafeArea(
      child: FocusTraversalGroup(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              children: [
                for (final child in children)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: child,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _AuthNotice extends StatelessWidget {
  const _AuthNotice({required this.message, this.icon = Icons.info_outline});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: JmcColors.paleLemon,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: JmcColors.navy, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    ),
  );
}
