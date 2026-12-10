import 'dart:async';
import 'dart:io';

import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';

/// Sends typed requests through the caller's scoped transport and session.
final class SessionCoursesRepository {
  const SessionCoursesRepository({
    required this.session,
    required this.origin,
    required JsonRequest request,
  }) : _request = request;

  final FixtureSessionController session;
  final Uri origin;
  final JsonRequest _request;

  Future<AccountsResult<LearningResponse>?> learning({int page = 1}) =>
      session.readWithSession(
        (token) => _read(CoursesRequests.learning(page: page), token),
      );

  Future<AccountsResult<EntitlementResponse>?> entitlement(int courseId) =>
      session.readWithSession(
        (token) => _read(CoursesRequests.entitlement(courseId), token),
      );

  Future<AccountsResult<T>?> readProtected<T>(CoursesRequest<T> request) {
    if (!request.operation.requiresActor || request.operation.isWrite) {
      throw ArgumentError('Expected an authenticated read.');
    }
    return session.readWithSession((token) => _read(request, token));
  }

  Future<AccountsResult<T>?> submitCompletion<T>(CoursesRequest<T> request) {
    if (request.operation != CoursesOperation.completeLesson &&
        request.operation != CoursesOperation.completeCourse) {
      throw ArgumentError('Expected a completion operation.');
    }
    return session.writeWithSession((token) => _read(request, token));
  }

  Future<AccountsResult<T>> _read<T>(
    CoursesRequest<T> request,
    String token,
  ) async {
    var status = 0;
    try {
      final response = await _request(
        request.method,
        origin.replace(
          path: request.route,
          queryParameters: request.query.isEmpty ? null : request.query,
        ),
        body: request.body,
        bearer: token,
        onResponse: (value, _) => status = value,
      );
      status = response.status;
      if (status == HttpStatus.ok) {
        return courseSessionResult(
          request.parseDecoded(status, response.payload),
        );
      }
      final error = AccountsEndpoints.me.parseDecoded(
        status: status,
        payload: response.payload,
      );
      if (error is AccountsApiFailure<CurrentUserResponse>) {
        return _failure(status, error.wireCode, error.requestId);
      }
    } on FormatException {
      // Retain the HTTP status even when a proxy or backend sends invalid JSON.
    } on IOException {
      // No valid response body is available.
    } on TimeoutException {
      // No valid response body is available.
    }
    if (status == 401 || status == 503) return _failure(status, null, null);
    return InvalidAccountsResponse(
      status,
      null,
      InvalidAccountsResponseKind.malformed,
    );
  }
}

AccountsResult<T> courseSessionResult<T>(CoursesResult<T> result) =>
    switch (result) {
      CoursesSuccess<T>(:final status, :final requestId, :final data) =>
        AccountsSuccess(status, requestId, data),
      CoursesFailure<T>(:final status, :final requestId, :final code) =>
        _failure(status, code, requestId),
    };

AccountsApiFailure<T> _failure<T>(
  int status,
  String? wireCode,
  String? requestId,
) => AccountsApiFailure(
  status,
  requestId,
  envelope: AccountsErrorEnvelope.jmc,
  code: switch ((status, wireCode)) {
    (401, 'TOKEN_EXPIRED') => AccountsErrorCode.tokenExpired,
    (401, 'SESSION_REVOKED') => AccountsErrorCode.sessionRevoked,
    (401, _) => AccountsErrorCode.authRequired,
    (503, _) => AccountsErrorCode.dependencyUnavailable,
    _ => null,
  },
  wireCode: wireCode ?? '',
  message: 'Courses request unavailable.',
);
