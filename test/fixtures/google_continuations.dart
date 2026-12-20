import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/auth/google_authentication.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'accounts_contract_fixtures.dart' as fixture;

const googlePath = '/wp-json/jmc-mobile/v1/auth/google';
const nativeField = 'student_standard_registration_agreement_3';
const notice =
    'By continuing, you agree to our <a href="https://jmc-dev.local/legal/a/" target="_blank" rel="noopener noreferrer">Terms and Conditions</a> and <a href="https://jmc-dev.local/legal/b/">Privacy Policy</a>.';
const meta = {'request_id': 'de107e32-0000-4000-9010-e755dbff0021'};
JsonResponse ok(Map<String, Object?> data, [int status = 200]) =>
    (status: status, payload: {'success': true, 'data': data, 'meta': meta});
JsonResponse rejected(int status, String code, [Map<String, Object?>? next]) =>
    (
      status: status,
      payload: {
        'success': false,
        'error': {
          'code': code,
          'message': 'Fixture',
          if (next != null) 'continuation': next,
        },
        'meta': meta,
      },
    );

Map<String, Object?> pair([int id = 9100, bool rotated = false]) => {
  ...fixture.session(rotated: rotated),
  'user': {...fixture.identity, 'id': id},
};
Map<String, Object?> prompt(
  String operation, {
  String seed = 'e',
  int ttl = 300,
  String? label = notice,
  Map<String, Object?>? names,
  bool verification = false,
}) => {
  'operation': operation,
  'token': seed * 64,
  'expires_in': ttl,
  'options': {
    if (operation == 'register') 'verification_required': verification,
    'fields': [
      if (label != null)
        {
          ...fixture.consentField,
          'name': operation == 'register' ? nativeField : 'login_terms',
          'html': label,
          'version': '2',
        },
    ],
    'consent_version': (operation == 'register' ? 'a' : 'b') * 64,
  },
  if (names != null) 'suggestions': names,
};

class GoogleLab implements GoogleAccountProvider {
  Duration clock = Duration.zero;
  int selections = 0;
  final calls = <String>[];
  final replies = <JsonResponse>[];
  Future<JsonResponse> Function(String, Map<String, Object?>?)? handler;
  Object? signIn = true, continuations = true;
  late final repo = ControlledAccountsRepository((
    method,
    uri, {
    body,
    bearer,
    onResponse,
  }) async {
    expect(uri.scheme, 'https');
    expect(uri.host, 'jmc-dev.local');
    expect(uri.hasQuery, false);
    if (uri.path.endsWith('/bootstrap'))
      return ok({
        ...fixture.bootstrap,
        'features': <String, Object?>{
          ...fixture.bootstrap['features'] as Map<String, Object?>,
          'google_sign_in': signIn,
          if (continuations != null) 'google_continuations': continuations,
        },
      });
    if (uri.path.startsWith(googlePath)) {
      expect(bearer == null, true);
      final path = uri.path.substring(googlePath.length);
      expect(method, path.endsWith('options') ? 'GET' : 'POST');
      calls.add(path);
      if (path == '/challenge') {
        expect(body?.isEmpty, true);
        return ok({
          'nonce': calls.length.toString().padLeft(43, 'a'),
          'expires_in': 300,
        });
      }
      if (path.isEmpty) expect(body?.keys, ['id_token']);
      if (path == '/cancel') {
        expect(body?.keys, ['continuation_token']);
        return ok({'cancelled': true});
      }
      if (path.isNotEmpty && !path.endsWith('options')) {
        expect(body!.containsKey('id_token'), false);
        expect(isAccountsHex64(body['continuation_token'] as String), true);
      }
    }
    if (handler != null) return handler!(uri.path, body);
    return replies.removeAt(0);
  }, unifiedGoogle: true);
  late final adapter = GoogleAccountsAdapter(repo, clock: () => clock);
  Future<void> boot() async {
    final result = await repo.send(
      AccountsEndpoints.bootstrap,
      const NoAccountsBody(),
    );
    expect(result, isA<AccountsSuccess<BootstrapResponse>>());
  }

  @override
  Future<String?> selectAccount({required String nonce}) async {
    selections++;
    expect(nonce.length, 43);
    return fixture.fixtureGoogleProof;
  }

  Future<GoogleAuthOutcome> start() async {
    await boot();
    return (await requestGoogleOutcome(
      (
        provider: this,
        challenge: adapter.challenge,
        exchange: adapter.exchange,
      ),
      isCurrent: () => true,
      submit: adapter.exchange,
    ))!;
  }
}

const signupInput = GoogleFormInput(
  firstName: 'Edited',
  lastName: 'Student',
  choices: {nativeField: true},
);
const linkInput = GoogleFormInput(
  password: fixture.fixturePassword,
  choices: {'login_terms': true},
);
const loginInput = GoogleFormInput(choices: {'login_terms': true});
