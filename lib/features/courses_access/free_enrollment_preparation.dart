import 'dart:async';
import 'dart:io';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/session_courses_repository.dart';

enum FreeEnrollmentOutcome {
  disabled,
  inProgress,
  confirmed,
  signInRequired,
  denied,
  conflict,
  serviceUnavailable,
  uncertain,
}

typedef FreeEnrollmentResult = ({
  FreeEnrollmentOutcome outcome,
  EntitlementResponse? entitlement,
  LearningResponse? learning,
});

/// Prepares the native workflow with fixture responses. No live transport or
/// reviewer entry point is connected to this mutation.
final class FreeEnrollmentPreparation {
  FreeEnrollmentPreparation.fixtures({
    required this.session,
    required this.freeEnrollmentEnabled,
    required this.submitFixture,
    required this.refreshEntitlement,
    required this.refreshLearning,
  });

  final FixtureSessionController session;
  final bool freeEnrollmentEnabled;
  final Future<CoursesFixtureResponse> Function(
    CoursesRequest<EnrollmentResponse> request,
    String bearer,
  )
  submitFixture;
  final Future<AccountsResult<EntitlementResponse>?> Function(int courseId)
  refreshEntitlement;
  final Future<AccountsResult<LearningResponse>?> Function() refreshLearning;

  final _attempts = <(int, int), FreeEnrollmentOutcome>{};

  Future<FreeEnrollmentResult> enroll(int courseId) async {
    if (!freeEnrollmentEnabled) return _result(FreeEnrollmentOutcome.disabled);
    final scope = session.accountScope;
    final user = session.presentation.identity;
    if (scope == null || user == null) {
      return _result(FreeEnrollmentOutcome.signInRequired);
    }
    final key = (user.id, courseId);
    if (_attempts[key] case final previous?) return _result(previous);

    final request = CoursesRequests.enroll(courseId);
    _attempts[key] = FreeEnrollmentOutcome.inProgress;
    var dispatched = false;
    int? status;
    AccountsResult<EnrollmentResponse>? result;
    try {
      result = await session.writeWithSession((bearer) async {
        dispatched = true;
        final response = await submitFixture(request, bearer);
        status = response.status;
        return courseSessionResult(request.parse(response));
      });
    } on FormatException {
      // The write can have succeeded even if confirmation is unusable.
    } on IOException {
      // The write can have reached the server before the connection failed.
    } on TimeoutException {
      // No mutation retry follows a timeout.
    }

    final outcome = switch (status) {
      401 => FreeEnrollmentOutcome.signInRequired,
      403 => FreeEnrollmentOutcome.denied,
      409 => FreeEnrollmentOutcome.conflict,
      503 => FreeEnrollmentOutcome.serviceUnavailable,
      _ when result is AccountsSuccess<EnrollmentResponse> =>
        FreeEnrollmentOutcome.confirmed,
      _ when dispatched => FreeEnrollmentOutcome.uncertain,
      _ => FreeEnrollmentOutcome.signInRequired,
    };
    if (outcome == FreeEnrollmentOutcome.signInRequired ||
        outcome == FreeEnrollmentOutcome.denied) {
      _attempts.remove(key);
    } else if (outcome != FreeEnrollmentOutcome.confirmed ||
        session.accountScope != scope) {
      _attempts[key] = outcome == FreeEnrollmentOutcome.confirmed
          ? FreeEnrollmentOutcome.uncertain
          : outcome;
    }
    if (session.accountScope != scope ||
        outcome != FreeEnrollmentOutcome.confirmed) {
      return _result(
        session.accountScope != scope &&
                outcome != FreeEnrollmentOutcome.signInRequired
            ? FreeEnrollmentOutcome.uncertain
            : outcome,
      );
    }

    // Neither read gates the other or confers authority on the write response.
    final entitlement = _refresh(() => refreshEntitlement(courseId));
    final learning = _refresh(refreshLearning);
    final access = await entitlement;
    final listing = await learning;
    _attempts[key] = outcome;
    if (session.accountScope != scope) {
      return _result(FreeEnrollmentOutcome.uncertain);
    }
    return (outcome: outcome, entitlement: access, learning: listing);
  }
}

FreeEnrollmentResult _result(FreeEnrollmentOutcome outcome) =>
    (outcome: outcome, entitlement: null, learning: null);

Future<T?> _refresh<T>(Future<AccountsResult<T>?> Function() read) async {
  try {
    final result = await read();
    return result is AccountsSuccess<T> ? result.data : null;
  } on FormatException {
    return null;
  } on IOException {
    return null;
  } on TimeoutException {
    return null;
  }
}
