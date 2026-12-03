import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';

/// A typed stand-in for the Accounts boundary used by offline consumers.
abstract interface class AccountsRepository {
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  });
}

/// The fixture simulates a failure before an HTTP response can exist.
final class AccountsFixtureOffline implements Exception {
  const AccountsFixtureOffline();
}
