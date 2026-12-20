import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/auth/google_authentication.dart';

const _audience =
    '150905822943-n6erog6pcraphiklj281pq7m69hb2cit.apps.googleusercontent.com';
const _channel = MethodChannel('jmc/google_credentials');

Future<GoogleCredentialChallenge> _challenge() async =>
    const GoogleCredentialChallenge('fixture_nonce', 300);

Future<GoogleAuthOutcome> _deny(String _) async => GoogleAuthStopped.denied;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  testWidgets(
    'interruption: native timeout and missing channel reply each release both locks',
    (tester) async {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final missing = Completer<String?>();
      var calls = 0;
      var exchanges = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls++;
        if (calls == 1) throw PlatformException(code: 'CREDENTIAL_TIMEOUT');
        if (calls == 2) return missing.future;
        return 'fixture-proof';
      });
      final auth = const GoogleOAuthConfiguration(_audience).bind(
        challenge: _challenge,
        exchange: (_) async {
          exchanges++;
          return GoogleAuthStopped.denied;
        },
      )!;
      Future<GoogleAuthOutcome?> attempt() => requestGoogleOutcome(
        auth,
        isCurrent: () => true,
        submit: auth.exchange,
      );
      expect(await attempt(), GoogleAuthStopped.interrupted);
      final lost = attempt();
      await tester.pump();
      await tester.pump(const Duration(seconds: 236));
      expect(await lost, GoogleAuthStopped.interrupted);
      missing.complete('late-fixture');
      await tester.pump();
      expect(exchanges, 0);
      expect(await attempt(), GoogleAuthStopped.denied);
      expect(exchanges, 1);
    },
  );

  testWidgets('interruption: missing challenge never opens picker', (
    tester,
  ) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final pending = Completer<GoogleCredentialChallenge>();
    var calls = 0;
    messenger.setMockMethodCallHandler(_channel, (_) async {
      calls++;
      return null;
    });
    final auth = const GoogleOAuthConfiguration(
      _audience,
    ).bind(challenge: () => pending.future, exchange: _deny)!;
    final result = requestGoogleOutcome(
      auth,
      isCurrent: () => true,
      submit: auth.exchange,
    );
    await tester.pump(const Duration(seconds: 21));
    expect(await result, GoogleAuthStopped.interrupted);
    pending.complete(await _challenge());
    await tester.pump();
    expect(calls, 0);
  });

  test('configuration needs both accepted adapters and a valid audience', () {
    const config = GoogleOAuthConfiguration.stakeholder;
    expect(config.serverClientId, _audience);
    expect(GoogleOAuthConfiguration.local.isConfigured, isFalse);
    expect(config.bind(challenge: null, exchange: _deny), isNull);
    expect(config.bind(challenge: _challenge, exchange: null), isNull);
    expect(
      config.bind(challenge: _challenge, exchange: _deny)?.exchange,
      same(_deny),
    );
    for (final invalid in [
      '',
      'https://example.invalid/client',
      '$_audience\n',
    ]) {
      expect(
        GoogleOAuthConfiguration(
          invalid,
        ).bind(challenge: _challenge, exchange: _deny),
        isNull,
      );
    }
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(config.bind(challenge: _challenge, exchange: _deny), isNull);
  });

  test(
    'consecutive native calls use exact fresh challenges after cancellation',
    () async {
      final calls = <MethodCall>[];
      var challenges = 0;
      final proofs = <String>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return calls.length == 1 ? null : 'fixture-proof-${calls.length}';
      });
      final authentication = const GoogleOAuthConfiguration(_audience).bind(
        challenge: () async =>
            GoogleCredentialChallenge('fixture_nonce_${++challenges}', 300),
        exchange: (token) async {
          proofs.add(token);
          return GoogleAuthStopped.verificationRequired;
        },
      )!;
      Future<GoogleAuthOutcome?> attempt() => requestGoogleOutcome(
        authentication,
        isCurrent: () => true,
        submit: authentication.exchange,
      );
      expect(await attempt(), GoogleAuthStopped.cancelled);
      expect(await attempt(), GoogleAuthStopped.verificationRequired);
      expect(await attempt(), GoogleAuthStopped.verificationRequired);
      expect(proofs, ['fixture-proof-2', 'fixture-proof-3']);
      expect(calls.map((call) => call.method), everyElement('selectAccount'));
      expect(calls.map((call) => call.arguments), [
        for (var n = 1; n <= 3; n++)
          {'serverClientId': _audience, 'nonce': 'fixture_nonce_$n'},
      ]);
    },
  );

  test(
    'bridge rejects concurrent requests and sanitizes provider errors',
    () async {
      final pending = Completer<String?>();
      var calls = 0;
      messenger.setMockMethodCallHandler(_channel, (_) async {
        if (++calls == 1) return pending.future;
        throw PlatformException(
          code: 'NO_CREDENTIAL',
          message: 'fixture sensitive detail',
        );
      });
      final provider = AndroidGoogleAccountProvider(serverClientId: _audience);
      final first = provider.selectAccount(nonce: 'first_nonce');
      final unavailable = throwsA(isA<GoogleAccountUnavailable>());
      await expectLater(
        provider.selectAccount(nonce: 'second_nonce'),
        unavailable,
      );
      pending.complete('fixture-proof');
      expect(await first, 'fixture-proof');
      await expectLater(
        provider.selectAccount(nonce: 'second_nonce'),
        unavailable,
      );
      await expectLater(provider.selectAccount(nonce: ''), unavailable);
      expect(calls, 2);
    },
  );

  test(
    'invalid or expired challenge and invalidated session never exchange proof',
    () async {
      var challenge = const GoogleCredentialChallenge('bad nonce', 300);
      var elapsed = Duration.zero;
      var delayAtChallenge = Duration.zero;
      var delayAtPicker = Duration.zero;
      var calls = 0;
      var exchanges = 0;
      var isCurrent = true;
      var invalidateAtPicker = false;
      messenger.setMockMethodCallHandler(_channel, (_) async {
        calls++;
        elapsed += delayAtPicker;
        if (invalidateAtPicker) isCurrent = false;
        return 'fixture-proof';
      });
      final authentication = const GoogleOAuthConfiguration(_audience).bind(
        challenge: () async {
          elapsed += delayAtChallenge;
          return challenge;
        },
        exchange: (_) async {
          exchanges++;
          return GoogleAuthStopped.denied;
        },
      )!;
      Future<GoogleAuthOutcome?> attempt() => requestGoogleOutcome(
        authentication,
        isCurrent: () => isCurrent,
        submit: authentication.exchange,
        elapsed: () => elapsed,
      );
      expect(await attempt(), GoogleAuthStopped.challengeRejected);
      challenge = const GoogleCredentialChallenge('first_nonce', 0);
      expect(await attempt(), GoogleAuthStopped.challengeRejected);
      challenge = const GoogleCredentialChallenge('second_nonce', 1);
      delayAtChallenge = const Duration(seconds: 1);
      expect(await attempt(), GoogleAuthStopped.challengeRejected);
      expect(calls, 0);
      delayAtChallenge = Duration.zero;
      delayAtPicker = const Duration(seconds: 1);
      expect(await attempt(), GoogleAuthStopped.challengeRejected);
      delayAtPicker = Duration.zero;
      invalidateAtPicker = true;
      expect(await attempt(), isNull);
      expect(calls, 2);
      expect(exchanges, 0);
    },
  );
}
