import 'dart:convert';

import 'accounts_responses.dart';

typedef AccountsBody = Map<String, Object?>;

final class ConsentSubmission {
  ConsentSubmission({
    required LoginOptions options,
    required Map<String, bool> choices,
  }) : this._(options.fields, options.consentVersion, choices);

  ConsentSubmission.registration({
    required RegistrationOptions options,
    required Map<String, bool> choices,
  }) : this._(options.fields, options.consentVersion, choices);

  ConsentSubmission._(
    List<ConsentField> fields,
    this.version,
    Map<String, bool> choices,
  ) : consents = Map.unmodifiable(choices) {
    final allowed = {
      for (final field in fields)
        if (!field.textOnly) field.name: field,
    };
    if (version.trim().isEmpty ||
        fields.map((field) => field.name).toSet().length != fields.length ||
        consents.length > 50 ||
        consents.keys.any(
          (name) =>
              !allowed.containsKey(name) || utf8.encode(name).length > 200,
        ) ||
        allowed.values.any(
          (field) => field.required && consents[field.name] != true,
        )) {
      throw ArgumentError('Invalid Accounts consent choices');
    }
    _checkText(version, 8192);
  }

  final String version;
  final Map<String, bool> consents;
}

sealed class AccountsRequest {
  const AccountsRequest();

  AccountsBody toJson();
}

final class NoAccountsBody extends AccountsRequest {
  const NoAccountsBody();

  @override
  AccountsBody toJson() => const {};
}

final class LoginRequest extends AccountsRequest {
  LoginRequest({
    required this.identifier,
    required this.password,
    this.consent,
  }) {
    _checkText(identifier, 254);
    _checkText(password, 4096);
  }

  final String identifier;
  final String password;
  final ConsentSubmission? consent;

  @override
  AccountsBody toJson() => {
    'identifier': identifier,
    'password': password,
    if (consent case final submission?) ...{
      'consent_version': submission.version,
      'consents': submission.consents,
    },
  };
}

final class RegistrationRequest extends AccountsRequest {
  RegistrationRequest({
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.username,
    required this.password,
    required this.passwordConfirmation,
    this.consent,
    this.deriveUsername = false,
  }) {
    _checkText(firstName, 100);
    _checkText(lastName, 100);
    _checkText(email, 100);
    _checkText(username, 60);
    _checkText(password, 4096, min: 8);
    _checkText(passwordConfirmation, 4096, min: 8);
    if (password != passwordConfirmation) {
      throw ArgumentError('Accounts password confirmation differs');
    }
  }

  final String firstName;
  final String lastName;
  final String email;
  final String username;
  final bool deriveUsername;
  final String password;
  final String passwordConfirmation;
  final ConsentSubmission? consent;

  @override
  AccountsBody toJson() => {
    'first_name': firstName,
    'last_name': lastName,
    'email': email,
    if (!deriveUsername) 'username': username,
    'password': password,
    'password_confirmation': passwordConfirmation,
    if (consent case final submission?) ...{
      'consent_version': submission.version,
      'consents': submission.consents,
    },
  };
}

final class VerificationResendRequest extends AccountsRequest {
  VerificationResendRequest({
    required this.identifier,
    required this.password,
  }) {
    _checkText(identifier, 8192);
    _checkText(password, 8192);
  }

  final String identifier;
  final String password;

  @override
  AccountsBody toJson() => {'identifier': identifier, 'password': password};
}

final class PasswordRecoveryRequest extends AccountsRequest {
  PasswordRecoveryRequest({required this.identifier, this.emailOnly = false}) {
    _checkText(identifier, 254);
  }

  final String identifier;

  final bool emailOnly;

  @override
  AccountsBody toJson() => {
    if (emailOnly) 'email': identifier else 'identifier': identifier,
  };
}

final class AccountVerificationRequest extends AccountsRequest {
  AccountVerificationRequest(this.email) {
    _checkText(email, 254);
  }
  final String email;
  @override
  AccountsBody toJson() => {'email': email};
}

final class AccountDeletionRequest extends AccountsRequest {
  AccountDeletionRequest(this.password, String confirmation) {
    _checkText(password, 4096);
    if (confirmation != 'DELETE')
      throw ArgumentError('Deletion confirmation required');
  }
  final String password;
  @override
  AccountsBody toJson() => {'password': password, 'confirmation': 'DELETE'};
}

final class RefreshRequest extends AccountsRequest {
  RefreshRequest({required this.refreshToken, this.expectedUserId}) {
    if (!isAccountsHex64(refreshToken)) {
      throw ArgumentError('Invalid Accounts token or nonce');
    }
  }

  // Local response check only. Never sent to Accounts.
  final int? expectedUserId;
  final String refreshToken;

  @override
  AccountsBody toJson() => {'refresh_token': refreshToken};
}

/// Accounts extracts the nonce from the signed ID token.
final class GoogleExchangeRequest extends AccountsRequest {
  GoogleExchangeRequest(this.idToken, {this.consent}) {
    _checkText(idToken, 8192);
    if (RegExp(r'\s').hasMatch(idToken)) {
      throw ArgumentError('Invalid Google credential');
    }
  }

  final String idToken;
  final ConsentSubmission? consent;

  @override
  AccountsBody toJson() => {
    'id_token': idToken,
    if (consent case final submission?) ...{
      'consent_version': submission.version,
      'consents': submission.consents,
    },
  };
}

bool validGoogleName(String text) {
  final trimmed = text.trim();
  return trimmed.isNotEmpty &&
      utf8.encode(trimmed).length <= 100 &&
      !RegExp(r'[<>\p{C}]', unicode: true).hasMatch(text);
}

sealed class _GoogleRedemption extends AccountsRequest {
  _GoogleRedemption(
    GoogleContinuation prompt,
    GoogleOperation operation,
    Map<String, bool> choices,
  ) : _token = prompt.token {
    final schema = prompt.options;
    if (prompt.operation != operation ||
        !isAccountsHex64(_token) ||
        !isAccountsHex64(schema.consentVersion)) {
      throw ArgumentError('Invalid continuation');
    }
    final selection = ConsentSubmission(options: schema, choices: choices);
    _consent = schema.fields.isEmpty
        ? null
        : ConsentSubmission(
            options: schema,
            choices: {
              for (final field in schema.fields)
                if (!field.textOnly)
                  field.name: selection.consents[field.name] ?? false,
            },
          );
  }

  final String _token;
  late final ConsentSubmission? _consent;

  @override
  AccountsBody toJson() => {
    'continuation_token': _token,
    if (_consent case final value?) ...{
      'consents': value.consents,
      'consent_version': value.version,
    },
  };
}

final class GoogleRegistrationRequest extends _GoogleRedemption {
  GoogleRegistrationRequest(
    GoogleContinuation prompt, {
    required String firstName,
    required String lastName,
    required Map<String, bool> choices,
  }) : firstName = firstName.trim(),
       lastName = lastName.trim(),
       super(prompt, GoogleOperation.register, choices) {
    if (!validGoogleName(firstName) || !validGoogleName(lastName)) {
      throw ArgumentError('Invalid name');
    }
  }
  final String firstName;
  final String lastName;

  @override
  AccountsBody toJson() => {
    ...super.toJson(),
    'first_name': firstName,
    'last_name': lastName,
  };
}

final class GooglePasswordLinkRequest extends _GoogleRedemption {
  GooglePasswordLinkRequest(
    GoogleContinuation prompt, {
    required this.password,
    required Map<String, bool> choices,
  }) : super(prompt, GoogleOperation.link, choices) {
    _checkText(password, 4096);
  }
  final String password;
  @override
  AccountsBody toJson() => {...super.toJson(), 'password': password};
}

final class GoogleContinueRequest extends _GoogleRedemption {
  GoogleContinueRequest(
    GoogleContinuation prompt,
    Map<String, bool> choices, {
    this.afterRegistration = false,
  }) : super(prompt, GoogleOperation.login, choices);

  // Client-side identity check only. Never add this to the wire body.
  final bool afterRegistration;
}

final class GoogleCancelRequest extends AccountsRequest {
  GoogleCancelRequest(this._token) {
    if (!isAccountsHex64(_token)) throw ArgumentError('Invalid continuation');
  }
  final String _token;
  @override
  AccountsBody toJson() => {'continuation_token': _token};
}

/// Historical FL-CP-007 fixture only.
final class GoogleLoginRequest extends AccountsRequest {
  GoogleLoginRequest({
    required this.idToken,
    required this.nonce,
    this.consent,
  }) {
    _checkText(idToken, 8192);
    if (!isAccountsHex64(nonce)) {
      throw ArgumentError('Invalid Accounts token or nonce');
    }
  }

  final String idToken;
  final String nonce;
  final ConsentSubmission? consent;

  @override
  AccountsBody toJson() => {
    'id_token': idToken,
    'nonce': nonce,
    if (consent case final submission?) ...{
      'consent_version': submission.version,
      'consents': submission.consents,
    },
  };
}

final class GoogleLinkRequest extends AccountsRequest {
  GoogleLinkRequest({
    required this.idToken,
    required this.nonce,
    required this.password,
  }) {
    _checkText(idToken, 8192);
    if (!isAccountsHex64(nonce)) {
      throw ArgumentError('Invalid Accounts token or nonce');
    }
    _checkText(password, 8192);
  }

  final String idToken;
  final String nonce;
  final String password;

  @override
  AccountsBody toJson() => {
    'id_token': idToken,
    'nonce': nonce,
    'password': password,
  };
}

final class ProfileUpdateRequest extends AccountsRequest {
  ProfileUpdateRequest({this.firstName, this.lastName, this.displayName}) {
    if (firstName != null) _checkText(firstName!, 100);
    if (lastName != null) _checkText(lastName!, 100);
    if (displayName != null) _checkText(displayName!, 100);
    if (firstName == null && lastName == null && displayName == null) {
      throw ArgumentError('Accounts profile update requires a name');
    }
  }

  final String? firstName;
  final String? lastName;
  final String? displayName;

  @override
  AccountsBody toJson() => {
    if (firstName != null) 'first_name': firstName,
    if (lastName != null) 'last_name': lastName,
    if (displayName != null) 'display_name': displayName,
  };
}

final class PasswordChangeRequest extends AccountsRequest {
  PasswordChangeRequest({
    required this.previousPassword,
    required this.newPassword,
    required this.passwordConfirmation,
  }) {
    _checkText(previousPassword, 4096);
    _checkText(newPassword, 4096);
    _checkText(passwordConfirmation, 4096);
    if (newPassword.runes.length < 8) {
      throw ArgumentError('Use at least eight password characters');
    }
    if (newPassword != passwordConfirmation) {
      throw ArgumentError('Accounts password confirmation differs');
    }
  }

  final String previousPassword;
  final String newPassword;
  final String passwordConfirmation;

  @override
  AccountsBody toJson() => {
    'previous_password': previousPassword,
    'new_password': newPassword,
    'password_confirmation': passwordConfirmation,
  };
}

final _hex64 = RegExp(r'^[0-9a-f]{64}$');

bool isAccountsHex64(String value) =>
    value.length == 64 && _hex64.hasMatch(value);

void _checkText(String value, int max, {int min = 1}) {
  final length = utf8.encode(value).length;
  if (length < min || length > max) {
    throw ArgumentError('Invalid Accounts request field length');
  }
}
