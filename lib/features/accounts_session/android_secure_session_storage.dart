import 'dart:convert';

import 'package:flutter/services.dart';

import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import 'secure_session_storage.dart';

enum SecureSessionEnvironment { controlledLocal, remoteAuthenticated, localMtp }

final class AndroidSecureSessionStorage implements RefreshAwareSessionStorage {
  const AndroidSecureSessionStorage(this.environment);

  final SecureSessionEnvironment environment;
  static const _channel = MethodChannel('jmc/secure_session');

  Map<String, String> _scope(Uri apiOrigin) {
    if (apiOrigin.scheme != 'https' ||
        apiOrigin.host.isEmpty ||
        apiOrigin.authority.contains('@') ||
        apiOrigin.hasQuery ||
        apiOrigin.hasFragment ||
        (apiOrigin.path.isNotEmpty && apiOrigin.path != '/')) {
      throw ArgumentError('Secure session storage requires an HTTPS origin.');
    }
    return {'environment': environment.name, 'origin': apiOrigin.origin};
  }

  @override
  Future<StoredSession?> read(Uri apiOrigin) async =>
      (await readRefreshState(apiOrigin)).stored;

  @override
  Future<({StoredSession? stored, bool refreshPending})> readRefreshState(
    Uri apiOrigin,
  ) async {
    final payload = await _channel.invokeMethod<String>(
      'read',
      _scope(apiOrigin),
    );
    if (payload == null) return (stored: null, refreshPending: false);
    final decoded = jsonDecode(payload);
    if (decoded
        case {
          'version': 1,
          'id': final int id,
          'access': final String access,
          'refresh': final String refresh,
          'expiresIn': final int expiresIn,
          'absoluteExpiry': final int absoluteExpiry,
          'accessExpiry': final int accessExpiry,
        }
        when id > 0 &&
            isAccountsHex64(access) &&
            isAccountsHex64(refresh) &&
            expiresIn >= 1 &&
            expiresIn <= 900 &&
            accessExpiry > 0 &&
            accessExpiry <= absoluteExpiry &&
            absoluteExpiry <= 8640000000000000) {
      return (
        refreshPending: decoded['refreshPending'] == true,
        stored: (
          session: SessionPair(
            accessToken: access,
            refreshToken: refresh,
            tokenType: SessionTokenType.bearer,
            expiresIn: expiresIn,
            sessionExpiresAt: DateTime.fromMillisecondsSinceEpoch(
              absoluteExpiry,
              isUtc: true,
            ),
            user: AccountIdentity(id: id, displayName: ''),
          ),
          accessExpiresAt: DateTime.fromMillisecondsSinceEpoch(
            accessExpiry,
            isUtc: true,
          ),
        ),
      );
    }
    throw const FormatException('Invalid saved session.');
  }

  @override
  Future<void> write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt,
  ) => _write(apiOrigin, session, accessExpiresAt);

  @override
  Future<void> writeRefreshPending(Uri origin, StoredSession stored) => _write(
    origin,
    stored.session,
    stored.accessExpiresAt,
    refreshPending: true,
  );

  Future<void> _write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt, {
    bool refreshPending = false,
  }) => _channel.invokeMethod<void>('write', {
    ..._scope(apiOrigin),
    'payload': jsonEncode({
      'version': 1,
      if (refreshPending) 'refreshPending': true,
      'id': session.user.id,
      'access': session.accessToken,
      'refresh': session.refreshToken,
      'expiresIn': session.expiresIn,
      'absoluteExpiry': session.sessionExpiresAt.millisecondsSinceEpoch,
      'accessExpiry': accessExpiresAt.millisecondsSinceEpoch,
    }),
  });

  @override
  Future<void> remove(Uri apiOrigin) =>
      _channel.invokeMethod<void>('remove', _scope(apiOrigin));
}
