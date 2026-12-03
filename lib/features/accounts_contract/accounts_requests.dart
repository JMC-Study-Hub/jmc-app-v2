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
    if (consents.length > 50 ||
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
  final String password;
  final String passwordConfirmation;
  final ConsentSubmission? consent;

  @override
  AccountsBody toJson() => {
    'first_name': firstName,
    'last_name': lastName,
    'email': email,
    'username': username,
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
  PasswordRecoveryRequest({required this.identifier}) {
    _checkText(identifier, 254);
  }

  final String identifier;

  @override
  AccountsBody toJson() => {'identifier': identifier};
}

final class RefreshRequest extends AccountsRequest {
  RefreshRequest({required this.refreshToken}) {
    if (!isAccountsHex64(refreshToken)) {
      throw ArgumentError('Invalid Accounts token or nonce');
    }
  }

  final String refreshToken;

  @override
  AccountsBody toJson() => {'refresh_token': refreshToken};
}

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
    _checkText(newPassword, 4096, min: 8);
    _checkText(passwordConfirmation, 4096, min: 8);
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
