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

typedef ConsentField = ({
  String name,
  String title,
  bool required,
  bool textOnly,
  String html,
  String version,
});

typedef LoginOptions = ({List<ConsentField> fields, String consentVersion});
typedef RegistrationOptions = ({
  List<ConsentField> fields,
  String consentVersion,
  bool nativeRegistration,
  String? registrationUrl,
  bool? verificationRequired,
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

enum RecoveryStatus { accepted }

enum PasswordStatus { passwordChanged }

typedef RegistrationResponse = ({RegistrationStatus status});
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
