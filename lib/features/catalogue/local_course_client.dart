import 'dart:async';
import 'dart:io';

import '../../shared/json_client.dart';
import '../../shared/debug_local_https_transport.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import 'course_contract_presentation.dart';

const localSyntheticCourseId = 26539;

typedef LocalCourseGet =
    Future<Object?> Function(
      Uri uri, {
      void Function(int status, Duration elapsed)? onResponse,
    });

final class LocalHttpsUnavailable implements Exception {
  const LocalHttpsUnavailable(this.message);

  final String message;
}

final class LocalCourseClient {
  const LocalCourseClient({
    required this.verifyHttps,
    required this.get,
    this.onResponse,
  });

  static final _detailsPath =
      '${CoursesRequest.namespace}/courses/$localSyntheticCourseId';
  static final _outlinePath = CoursesRequests.outline(
    localSyntheticCourseId,
  ).route;

  static Set<String> get authorizedPaths => {_detailsPath, _outlinePath};

  final Future<void> Function() verifyHttps;
  final LocalCourseGet get;
  final void Function(String endpoint, int status, Duration elapsed)?
  onResponse;

  Future<CourseContractPresentation> load() async {
    try {
      await verifyHttps();
    } on TlsException {
      throw const LocalHttpsUnavailable(
        'Trusted HTTPS could not be established for jmc-dev.local.',
      );
    } on SocketException {
      throw const LocalHttpsUnavailable(
        'Could not resolve or connect to jmc-dev.local through ADB reverse.',
      );
    } on TimeoutException {
      throw const LocalHttpsUnavailable(
        'Timed out connecting to jmc-dev.local over HTTPS.',
      );
    }

    final (details, outline) = await (
      _loadSection(_detailsPath, CourseContractPresentation.readDetails),
      _loadSection(_outlinePath, CourseContractPresentation.readOutline),
    ).wait;
    return CourseContractPresentation.fromSections(
      details: details,
      outline: outline,
    );
  }

  Future<FixtureSection<T>> _loadSection<T>(
    String path,
    FixtureSection<T> Function(CoursesFixtureAdapter, int) parse,
  ) async {
    try {
      final payload = await get(
        Uri.https(localCoursesHost, path),
        onResponse: (status, elapsed) =>
            onResponse?.call(path, status, elapsed),
      );
      return parse(
        CoursesFixtureAdapter.decoded(HttpStatus.ok, payload),
        localSyntheticCourseId,
      );
    } on JsonHttpException {
      return (state: CourseFixtureState.unavailable, data: null);
    } on FormatException {
      return (state: CourseFixtureState.invalid, data: null);
    } on IOException {
      return (state: CourseFixtureState.connectionFailure, data: null);
    } on TimeoutException {
      return (state: CourseFixtureState.connectionFailure, data: null);
    }
  }
}
