import 'dart:async';
import 'dart:io';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';

const approvedLocalStudents = {
  'jmc_test_student_01': 8983,
  'jmc_test_student_02': 8984,
};

typedef _Endpoint = AccountsEndpoint<AccountsRequest, Object?>;
typedef LocalAccountsRequest =
    Future<JsonResponse> Function(
      String method,
      Uri uri, {
      Map<String, Object?>? body,
      String? bearer,
      void Function(int status, Duration elapsed)? onResponse,
    });

final class ControlledAccountsRepository implements AccountsRepository {
  ControlledAccountsRepository(this._request, {this.onStatus});

  static const _endpoints = <_Endpoint>{
    AccountsEndpoints.bootstrap,
    AccountsEndpoints.loginOptions,
    AccountsEndpoints.login,
    AccountsEndpoints.me,
    AccountsEndpoints.refresh,
    AccountsEndpoints.logout,
    AccountsEndpoints.logoutAll,
  };

  static Set<DebugLocalRoute> get authorizedRoutes => {
    for (final endpoint in _endpoints)
      (
        path: endpoint.route,
        method: endpoint.method.name.toUpperCase(),
        query: null,
        bearer: endpoint.requiresBearer,
        body: endpoint.hasBody,
      ),
  };

  final LocalAccountsRequest _request;
  final void Function(String path, int status)? onStatus;

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    if (!_endpoints.contains(endpoint) ||
        endpoint.requiresBearer != (accessToken != null) ||
        (accessToken != null && !isAccountsHex64(accessToken))) {
      throw ArgumentError('Unauthorized controlled Accounts operation.');
    }
    final expectedId = request is LoginRequest
        ? approvedLocalStudents[request.identifier]
        : null;
    if (request is LoginRequest && expectedId == null) {
      throw ArgumentError('Only approved synthetic usernames are permitted.');
    }
    try {
      final response = await _request(
        endpoint.method.name.toUpperCase(),
        Uri.https(localCoursesHost, endpoint.route),
        body: endpoint.encode(request),
        bearer: accessToken,
        onResponse: (status, _) => onStatus?.call(endpoint.route, status),
      );
      final result = endpoint.parseDecoded(
        status: response.status,
        payload: response.payload,
      );
      if (result case AccountsSuccess(:final data) when data is SessionPair) {
        if (!approvedLocalStudents.containsValue(data.user.id) ||
            (expectedId != null && data.user.id != expectedId)) {
          return InvalidAccountsResponse(
            result.status,
            result.requestId,
            InvalidAccountsResponseKind.malformed,
          );
        }
      }
      return result;
    } on FormatException {
      throw const AccountsFixtureOffline();
    } on IOException {
      throw const AccountsFixtureOffline();
    } on TimeoutException {
      throw const AccountsFixtureOffline();
    }
  }
}
