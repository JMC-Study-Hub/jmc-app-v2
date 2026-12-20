enum RegistrationMode { website, nativeCandidate }

enum AccountsFeature {
  emailLogin('email_login'),
  registration('registration'),
  nativeRegistration('native_registration'),
  passwordRecovery('password_recovery'),
  googleSignIn('google_sign_in'),
  profile('profile'),
  accountDeletion('account_deletion'),
  nativeQuizzes('native_quizzes'),
  freeEnrollment('free_enrollment'),
  pushNotifications('push_notifications'),
  mobileCheckout('mobile_checkout');

  const AccountsFeature(this.wireName);
  final String wireName;
}

typedef BootstrapResponse = ({
  String apiVersion,
  Map<AccountsFeature, bool> features,
  Map<String, bool> additionalFeatures,
  RegistrationMode registrationMode,
  String? registrationUrl,
  String? recoveryUrl,
});

extension GoogleCapabilities on BootstrapResponse {
  bool get supportsProductionGoogle =>
      supportsGoogleContinuations &&
      additionalFeatures['google_keys_ready'] == true;

  bool get supportsGoogleContinuations =>
      features[AccountsFeature.googleSignIn] == true &&
      additionalFeatures['google_continuations'] == true;
}

enum GoogleOperation { register, link, login }

/// Never use a record here. Its generated toString would expose the credential.
final class GoogleContinuation {
  const GoogleContinuation({
    required this.operation,
    required this.token,
    required this.expiresIn,
    required this.options,
    this.verificationRequired,
    this.firstName = '',
    this.lastName = '',
  });
  final GoogleOperation operation;
  final String token;
  final int expiresIn;
  final LoginOptions options;
  final bool? verificationRequired;
  final String firstName;
  final String lastName;
}

sealed class GoogleRegistrationResult {
  const GoogleRegistrationResult();
}

final class GoogleRegistered extends GoogleRegistrationResult {
  const GoogleRegistered(this.session);
  final SessionPair session;
}

final class GoogleVerificationPending extends GoogleRegistrationResult {
  const GoogleVerificationPending();
}

final class GoogleLoginPending extends GoogleRegistrationResult {
  const GoogleLoginPending(this.continuation);
  final GoogleContinuation continuation;
}

typedef ConsentField = ({
  String name,
  String title,
  bool required,
  bool textOnly,
  String html,
  String version,
});

typedef LoginOptions = ({List<ConsentField> fields, String consentVersion});
typedef GoogleRegistrationOptions = ({
  LoginOptions consent,
  bool verificationRequired,
});
typedef RegistrationOptions = ({
  List<ConsentField> fields,
  String consentVersion,
  bool nativeRegistration,
  String? registrationUrl,
  bool? verificationRequired,
  bool selectableUsername,
});

final class AccountIdentity {
  const AccountIdentity({required this.id, required this.displayName});
  final int id;
  final String displayName;
}

typedef CurrentUserResponse = ({AccountIdentity user});

enum SessionTokenType { bearer }

// Use a class so its default string representation contains no token or PII.
final class SessionPair {
  const SessionPair({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    required this.expiresIn,
    required this.sessionExpiresAt,
    required this.user,
  });

  final String accessToken;
  final String refreshToken;
  final SessionTokenType tokenType;
  final int expiresIn;
  final DateTime sessionExpiresAt;
  final AccountIdentity user;
}

enum RegistrationStatus { verificationRequired, created }

enum VerificationDelivery { sent, resendRequired, notRequired }

enum RecoveryStatus { accepted }

enum PasswordStatus { passwordChanged }

typedef RegistrationResponse = ({
  RegistrationStatus status,
  VerificationDelivery? verificationDelivery,
});
typedef RecoveryResponse = ({RecoveryStatus status});
typedef LogoutResponse = ({bool revoked});
typedef GoogleLinkResponse = ({bool linked});
typedef PasswordChangeResponse = ({PasswordStatus status, bool reauthenticate});

final class GoogleChallenge {
  const GoogleChallenge({required this.nonce, required this.expiresIn});
  final String nonce;
  final int expiresIn;
}

final class AccountProfile {
  const AccountProfile({
    required this.id,
    required this.username,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.displayName,
  });

  final int id;
  final String username;
  final String email;
  final String firstName;
  final String lastName;
  final String displayName;
}

typedef ProfileResponse = ({AccountProfile profile});
