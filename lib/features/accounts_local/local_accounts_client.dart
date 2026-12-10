import 'dart:async';
import 'dart:io';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';

typedef LocalAccountsGet =
    Future<JsonResponse> Function(
      Uri uri, {
      void Function(int status, Duration elapsed)? onResponse,
    });

final class LocalAccountsResult {
  const LocalAccountsResult({
    required this.bootstrap,
    required this.bootstrapStatus,
    required this.anonymousStatus,
    required this.anonymousUnavailable,
    required this.expectedDependencyMessage,
  });

  final AccountsSuccess<BootstrapResponse>? bootstrap;
  final int? bootstrapStatus;
  final int? anonymousStatus;
  final bool anonymousUnavailable;
  final bool expectedDependencyMessage;
}

final class LocalAccountsClient {
  const LocalAccountsClient({
    required this.verifyHttps,
    required this.get,
    this.onResponse,
  });

  static Set<String> get authorizedPaths => {
    AccountsEndpoints.bootstrap.route,
    AccountsEndpoints.me.route,
  };

  static const dependencyMessage =
      'Local smoke candidate: authentication disabled.';

  final Future<void> Function() verifyHttps;
  final LocalAccountsGet get;
  final void Function(String route, int status, Duration elapsed)? onResponse;

  Future<LocalAccountsResult> load() async {
    await verifyHttps();
    final (bootstrap, anonymous) = await (
      _read(AccountsEndpoints.bootstrap),
      _read(AccountsEndpoints.me),
    ).wait;
    final bootstrapResult = bootstrap.result;
    final dependency = switch (anonymous.result) {
      final AccountsApiFailure<CurrentUserResponse> failure
          when failure.status == HttpStatus.serviceUnavailable &&
              failure.code == AccountsErrorCode.dependencyUnavailable =>
        failure,
      _ => null,
    };
    return LocalAccountsResult(
      bootstrap: bootstrapResult is AccountsSuccess<BootstrapResponse>
          ? bootstrapResult
          : null,
      bootstrapStatus: bootstrap.status,
      anonymousStatus: anonymous.status,
      anonymousUnavailable: dependency != null,
      expectedDependencyMessage: dependency?.message == dependencyMessage,
    );
  }

  Future<({int? status, AccountsResult<T>? result})> _read<T>(
    AccountsEndpoint<NoAccountsBody, T> endpoint,
  ) async {
    int? observedStatus;
    try {
      // The transport has no credential interface. The /auth/me probe is
      // anonymous and stays outside the fixture session and refresh lifecycle.
      final response = await get(
        Uri.https(localCoursesHost, endpoint.route),
        onResponse: (status, elapsed) {
          observedStatus = status;
          onResponse?.call(endpoint.route, status, elapsed);
        },
      );
      return (
        status: response.status,
        result: endpoint.parseDecoded(
          status: response.status,
          payload: response.payload,
        ),
      );
    } on JsonHttpException catch (error) {
      return (status: error.status, result: null);
    } on FormatException {
      return (status: observedStatus, result: null);
    } on IOException {
      return (status: observedStatus, result: null);
    } on TimeoutException {
      return (status: observedStatus, result: null);
    }
  }
}
