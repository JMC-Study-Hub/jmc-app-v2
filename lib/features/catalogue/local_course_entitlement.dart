import 'dart:async';
import 'dart:io';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_responses.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import 'local_course_client.dart';

final class LocalCourseEntitlement {
  const LocalCourseEntitlement(this._requestResponse);

  final Future<JsonResponse> Function(
    String method,
    Uri uri, {
    String? bearer,
    void Function(int status, Duration elapsed)? onResponse,
  })
  _requestResponse;
  static final _request = CoursesRequests.entitlement(localSyntheticCourseId);
  static DebugLocalRoute get route => (
    path: _request.route,
    method: 'GET',
    query: null,
    bearer: true,
    body: false,
  );

  Future<AccountsResult<EntitlementResponse>> read(String token) async {
    var status = 0;
    try {
      final response = await _requestResponse(
        'GET',
        Uri.https(localCoursesHost, route.path),
        bearer: token,
        onResponse: (value, _) => status = value,
      );
      status = response.status;
      if (status == HttpStatus.ok) {
        final parsed = CoursesFixtureAdapter.decoded(
          status,
          response.payload,
        ).entitlement(courseId: localSyntheticCourseId);
        if (parsed is CoursesSuccess<EntitlementResponse>) {
          return AccountsSuccess(status, parsed.requestId, parsed.data);
        }
      } else {
        final error = AccountsEndpoints.me.parseDecoded(
          status: status,
          payload: response.payload,
        );
        if (error is AccountsApiFailure<CurrentUserResponse>) {
          return AccountsApiFailure(
            status,
            error.requestId,
            envelope: error.envelope,
            code: status == HttpStatus.unauthorized
                ? switch (error.code) {
                    AccountsErrorCode.tokenExpired =>
                      AccountsErrorCode.tokenExpired,
                    AccountsErrorCode.sessionRevoked =>
                      AccountsErrorCode.sessionRevoked,
                    _ => AccountsErrorCode.authRequired,
                  }
                : error.code,
            wireCode: error.wireCode,
            message: error.message,
          );
        }
      }
    } on FormatException {
      // Do not turn malformed payloads into an access decision.
    } on IOException {
      // The transport may fail before there is an HTTP status.
    } on TimeoutException {
      // A timed-out response carries no entitlement.
    }
    if (status == HttpStatus.unauthorized) {
      return const AccountsApiFailure(
        HttpStatus.unauthorized,
        null,
        envelope: AccountsErrorEnvelope.jmc,
        code: AccountsErrorCode.authRequired,
        wireCode: 'AUTH_REQUIRED',
        message: 'Authentication was rejected.',
      );
    }
    return InvalidAccountsResponse(
      status,
      null,
      InvalidAccountsResponseKind.malformed,
    );
  }
}
