import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/academic_write_authorization.dart';

/// Called inside the session write callback with the same bearer as the POST.
/// The caller must refresh native eligibility before invoking this guard.
Future<AccountsResult<T>> withAcademicWriteAuthorization<T>({
  required FixtureSessionController session,
  required JsonRequest request,
  required String bearer,
  required int resourceId,
  required bool lesson,
  required bool Function() nativeEligible,
  required bool Function() stillCurrent,
  required Future<AccountsResult<T>> Function() dispatch,
  DateTime Function()? clock,
}) async {
  final denied = AccountsMutationNotDispatched<T>();
  final scope = session.authorizationContext;
  bool current() =>
      scope != null &&
      session.authorizationContext == scope &&
      session.presentation.identity?.id == academicPhysicalActorId &&
      stillCurrent();
  if (!current() || !nativeEligible()) return denied;
  final binding = WidgetsBinding.instance;
  final initialState = binding.lifecycleState;
  if (initialState != null && initialState != AppLifecycleState.resumed)
    return denied;
  var lifecycleChanged = false;
  final lifecycle = AppLifecycleListener(
    onStateChange: (_) => lifecycleChanged = true,
  );
  final elapsed = Stopwatch()..start();
  AccountsResult<AcademicWriteAuthorization> authorization;
  try {
    final response = await request(
      'GET',
      Uri.https(localCoursesHost, academicWriteAuthorizationRoute.path),
      bearer: bearer,
    );
    authorization = parseAccountsEnvelope(
      response.status,
      response.payload,
      AcademicWriteAuthorization.parse,
    );
  } on IOException {
    return denied;
  } on TimeoutException {
    return denied;
  } on FormatException {
    return denied;
  } finally {
    lifecycle.dispose();
  }
  if (authorization.status == 401) {
    if (authorization is AccountsApiFailure<AcademicWriteAuthorization>) {
      return AccountsApiFailure<T>(
        authorization.status,
        authorization.requestId,
        envelope: authorization.envelope,
        code: authorization.code,
        wireCode: authorization.wireCode,
        message: authorization.message,
      );
    }
    return denied;
  }
  final checkedAt = (clock ?? DateTime.now)();
  if (lifecycleChanged ||
      !current() ||
      !nativeEligible() ||
      authorization is! AccountsSuccess<AcademicWriteAuthorization> ||
      checkedAt.difference(authorization.data.serverNow).abs() >
          const Duration(seconds: 30) ||
      !authorization.data.permits(
        resourceId: resourceId,
        lesson: lesson,
        elapsed: elapsed.elapsed,
      )) {
    return denied;
  }
  return dispatch();
}
