import 'dart:convert';
import 'dart:developer';

import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_local/controlled_accounts_repository.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import 'local_learning_repository.dart';
import 'session_courses_repository.dart';

/// Explicit, read-only diagnostic for the existing authenticated debug session.
void registerLocalProgressReadiness(
  SessionCoursesRepository courses,
  ProtectedReadingRequest? richReading,
) {
  registerExtension('ext.jmc.localProgressReadiness', (_, _) async {
    final session = courses.session;
    final scope = session.accountScope;
    if (scope == null ||
        session.presentation.identity?.id != localProgressAcceptanceStudentId) {
      return ServiceExtensionResponse.result(
        jsonEncode({'approvedSession': false}),
      );
    }
    final identity = await session.currentUser();
    final report = <String, Object?>{
      'identity': _check(
        identity,
        (CurrentUserResponse data) => <String, Object?>{
          'approvedStudent': data.user.id == localProgressAcceptanceStudentId,
        },
      ),
    };
    if (identity is! AccountsSuccess<CurrentUserResponse> ||
        identity.data.user.id != localProgressAcceptanceStudentId ||
        session.accountScope != scope) {
      return ServiceExtensionResponse.result(jsonEncode(report));
    }
    final authorization = session.authorizationContext;
    const course = localProgressAcceptanceCourseId;
    final (learning, entitlement, curriculum, formal) = await (
      courses.learning(force: true),
      courses.entitlement(course),
      courses.readProtected(CoursesRequests.localCurriculum(course)),
      courses.readProtected(CoursesRequests.localCompletion(course)),
    ).wait;
    report['learning'] = _check(
      learning,
      (LearningResponse data) => {
        'approvedCourseListed': data.items.any((item) => item.id == course),
        'candidateCounts': data.pagination.countsAreCandidates,
      },
    );
    report['entitlement'] = _check(
      entitlement,
      (EntitlementResponse data) => {'entitled': data.entitled},
    );
    report['curriculum'] = _check(
      curriculum,
      (LocalCurriculumResponse data) => {
        'approvedTopics': data.topics.map((topic) => topic.id).toList(),
        'nextItem': data.curriculum.nextLessonId,
        'percent': data.progress.percent,
        'completedItems': data.progress.completedItems,
        'totalItems': data.progress.totalItems,
        'lessons': [
          for (final item in data.curriculum.items)
            {
              'id': item.id,
              'accessible': item.accessible,
              'completed': item.completed,
            },
        ],
      },
    );
    report['formal'] = _check(
      formal,
      (LocalCourseCompletion data) => {
        'completed': data.completed,
        'canComplete': data.canComplete,
      },
    );
    for (final id in localProgressAcceptanceLessonIds) {
      if (authorization == null ||
          authorization != session.authorizationContext)
        break;
      final legacy = await courses.readProtected(
        CoursesRequests.localReadingLesson(course, id),
      );
      report['lesson${id}Legacy'] = _check(legacy, _reading);
      if (richReading != null &&
          authorization == session.authorizationContext) {
        final rich = await courses.readProtectedReading(
          CoursesRequests.localReadingLesson(course, id, rich: true),
          richReading,
        );
        report['lesson${id}Rich'] = _check(rich, _reading);
      }
    }
    return ServiceExtensionResponse.result(
      jsonEncode(
        authorization == session.authorizationContext
            ? report
            : {'sessionChanged': true},
      ),
    );
  });
}

Map<String, Object?> _reading(ProtectedLessonResponse data) => {
  'hasReading': data.contentHtml.trim().isNotEmpty,
  'rich': data.richContent != null,
  'completed': data.completed,
  'canPlayVideo': data.videoPlayback?.canPlay == true,
};

Map<String, Object?> _check<T>(
  AccountsResult<T>? result,
  Map<String, Object?> Function(T) summarize,
) => {
  'http': result?.status,
  'parsed': result is AccountsSuccess<T>,
  if (result is AccountsSuccess<T>) ...summarize(result.data),
  if (result is AccountsApiFailure<T> &&
      RegExp(r'^[A-Z_]{3,64}$').hasMatch(result.wireCode ?? ''))
    'code': result.wireCode,
};
