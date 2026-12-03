import 'dart:convert';

String success(Map<String, Object?> data) => jsonEncode({
  'success': true,
  'data': data,
  'meta': {'request_id': 'fixture-accounts-001'},
});

String jmcError(String code) => jsonEncode({
  'success': false,
  'error': {'code': code, 'message': 'Synthetic Accounts error.'},
  'meta': {'request_id': 'fixture-accounts-error-001'},
});

const wordpressDependencyError = '''
{"code":"DEPENDENCY_UNAVAILABLE","message":"Service unavailable.","data":{"status":503}}
''';

const fixtureIdentifier = 'student@example.invalid';
const fixturePassword = 'fixture-only-password';
const fixtureGoogleProof = 'fixture-google-proof-not-a-jwt';
final fixtureNonce = List.filled(64, 'e').join();
final fixtureClock = DateTime.utc(2026, 12, 3, 9);
const fixtureAbsoluteExpiry = '2027-01-02T09:00:00+00:00';

const identity = {'id': 101, 'display_name': 'Sample Student'};

Map<String, Object?> session({bool rotated = false}) => {
  'access_token': List.filled(64, rotated ? 'c' : 'a').join(),
  'refresh_token': List.filled(64, rotated ? 'd' : 'b').join(),
  'token_type': 'Bearer',
  'expires_in': 900,
  'session_expires_at': fixtureAbsoluteExpiry,
  'user': identity,
};

const bootstrap = {
  'api_version': '1',
  'features': {
    'email_login': true,
    'registration': true,
    'native_registration': false,
    'password_recovery': true,
    'google_sign_in': false,
    'profile': true,
    'account_deletion': false,
    'native_quizzes': false,
    'free_enrollment': false,
    'push_notifications': false,
    'mobile_checkout': false,
  },
  'registration_mode': 'website',
  'registration_url': 'https://staging.jmcstudyhub.com/fixture-registration',
  'recovery_url': 'https://staging.jmcstudyhub.com/fixture-recovery',
};

const consentField = {
  'name': 'terms_conditions',
  'title': 'Terms and conditions',
  'required': true,
  'text_only': false,
  'html': 'Terms and conditions',
  'version': 'legacy',
};

const loginOptions = {
  'fields': [consentField],
  'consent_version': 'fixture-consent-version',
};

const registrationOptions = {
  ...loginOptions,
  'native_registration': false,
  'registration_url': null,
};

const pendingRegistration = {'status': 'verification_required'};
const accepted = {'status': 'accepted'};
const currentUser = {'user': identity};
const revoked = {'revoked': true};
const linked = {'linked': true};
const passwordChanged = {'status': 'password_changed', 'reauthenticate': true};
final challenge = {'nonce': fixtureNonce, 'expires_in': 300};

const profile = {
  'profile': {
    ...identity,
    'username': 'sample_student',
    'email': fixtureIdentifier,
    'first_name': 'Sample',
    'last_name': 'Student',
  },
};
