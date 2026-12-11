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

/// Binds one controller to one approved Accounts origin and storage provider.
typedef SessionPersistence = ({SecureSessionStorage storage, Uri origin});
