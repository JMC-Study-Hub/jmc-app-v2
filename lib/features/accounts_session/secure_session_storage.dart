import '../accounts_contract/accounts_responses.dart';

typedef StoredSession = ({SessionPair session, DateTime accessExpiresAt});

abstract interface class SecureSessionStorage {
  Future<StoredSession?> read(Uri apiOrigin);
  Future<void> write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt,
  );
  Future<void> remove(Uri apiOrigin);
}

/// Stores the in-flight rotation marker atomically with the credential pair.
abstract interface class RefreshAwareSessionStorage
    implements SecureSessionStorage {
  Future<({StoredSession? stored, bool refreshPending})> readRefreshState(
    Uri origin,
  );
  Future<void> writeRefreshPending(Uri origin, StoredSession stored);
}

/// Binds one controller to one approved Accounts origin and storage provider.
typedef SessionPersistence = ({SecureSessionStorage storage, Uri origin});
