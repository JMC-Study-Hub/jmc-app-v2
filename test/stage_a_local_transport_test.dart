import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/courses_contract/quiz_overview.dart';
import 'package:jmc_app_v2/features/courses_repository/local_learning_repository.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/stage_a_rc1.dart';

void main() {
  test(
    'Stage A local session, curriculum and quiz discovery stay scoped across account changes',
    () async {
      var actor = 8996;
      final calls = <(String, String)>[];
      final accounts = ControlledAccountsRepository((
        method,
        uri, {
        body,
        bearer,
        onResponse,
      }) async {
        calls.add((method, uri.path));
        final data = switch (uri.path) {
          '/wp-json/jmc-mobile/v1/app/bootstrap' => {
            ...fixture.bootstrap,
            'registration_url':
                'https://jmc-dev.local/student-registration-page/',
          },
          '/wp-json/jmc-mobile/v1/auth/login' => {
            ...fixture.session(),
            'user': {'id': actor, 'display_name': 'Fixture student'},
          },
          '/wp-json/jmc-mobile/v1/auth/logout' => fixture.revoked,
          _ => throw StateError('Unexpected Accounts route'),
        };
        return (status: 200, payload: jsonDecode(fixture.success(data)));
      }, stageARead: true);
      final session = FixtureSessionController(
        repository: accounts,
        clock: () => fixture.fixtureClock,
      );
      addTearDown(session.dispose);
      final courses = controlledLocalCourses(
        session: session,
        stageA: true,
        request: (method, uri, {body, bearer, onResponse}) async {
          calls.add((method, uri.path));
          expect(method, 'GET');
          expect(body, isNull);
          expect(bearer, fixture.session()['access_token']);
          if (actor == 8988) {
            return (
              status: 403,
              payload: jsonDecode(fixture.jmcError('ACCESS_DENIED')),
            );
          }
          if (uri.path.endsWith('/quizzes/26583')) {
            return (
              status: 200,
              payload: jsonDecode(fixture.success(stageAQuiz)),
            );
          }
          expect(
            uri.path,
            '/wp-json/jmc-mobile/v1/courses/26580/curriculum/full',
          );
          final outline =
              jsonDecode(jsonEncode(stageACurriculum)) as Map<String, dynamic>;
          if (actor == 9011) {
            final items = (outline['topics'] as List).first['items'] as List;
            (items[1] as Map<String, dynamic>).addAll({
              'access': 'locked',
              'lock_reason': 'CONTENT_LOCKED',
              'unlock_message': 'Complete the preceding lesson.',
            });
          }
          return (status: 200, payload: jsonDecode(fixture.success(outline)));
        },
      );
      addTearDown(courses.dispose);
      final repository = LocalLearningRepository.stageA(courses, 26580);
      expect(
        await accounts.send(
          AccountsEndpoints.bootstrap,
          const NoAccountsBody(),
        ),
        isA<AccountsSuccess<BootstrapResponse>>(),
      );
      expect(accounts.validateIdentifier('jmc_test_student_01'), isNotNull);
      for (final (id, name) in [
        (8996, 'jmc_v2_academic_lab'),
        (9011, 'jmc_stage_a_negative_20261220'),
        (8988, 'jmc_test_quiz_01'),
      ]) {
        actor = id;
        await session.login(
          LoginRequest(identifier: name, password: fixture.fixturePassword),
        );
        expect(session.presentation.identity?.id, id);
        expect(repository.canDiscoverQuiz(26583), isFalse);
        final entitlement = await repository.entitlement();
        if (id == 8988) {
          expect(entitlement?.status, 403);
          expect(await repository.curriculum(), isNull);
        } else {
          expect(entitlement, isA<AccountsSuccess<EntitlementResponse>>());
          expect(
            await repository.curriculum(),
            isA<AccountsSuccess<LocalCurriculumResponse>>(),
          );
        }
        final beforeQuiz = calls.length;
        final quiz = await repository.quizOverview(26583);
        if (id == 8996) {
          expect(quiz, isA<AccountsSuccess<QuizOverview>>());
          expect(
            (quiz as AccountsSuccess<QuizOverview>).data.canStart,
            isFalse,
          );
          expect(quiz.data.canSubmit, isFalse);
        } else {
          expect(quiz, isNull);
          expect(calls, hasLength(beforeQuiz));
        }
        expect(repository.canSubmitCourse, isFalse);
        expect(repository.canSubmitLesson, isFalse);
        expect(repository.supportsLesson(26582), isFalse);
        expect(repository.supportsVideoPlayback(26582), isFalse);
        await session.signOut();
        expect(repository.canDiscoverQuiz(26583), isFalse);
        expect(await repository.curriculum(), isNull);
      }
    },
  );

  test(
    'Stage A transport permits only bearer fixture GETs for acceptance actors',
    () {
      const course = (
        path: '/wp-json/jmc-mobile/v1/courses/26580/curriculum/full',
        method: 'GET',
        query: null,
        body: false,
        bearer: true,
      );
      const quiz = (
        path: '/wp-json/jmc-mobile/v1/quizzes/26588',
        method: 'GET',
        query: null,
        body: false,
        bearer: true,
      );
      for (final actor in [8996, 9011, 8988]) {
        expect(allowsStageALocalRead(course, actor), isTrue);
        expect(allowsStageALocalRead(quiz, actor), isTrue);
      }
      for (final actor in [null, 8983, 9010]) {
        expect(allowsStageALocalRead(course, actor), isFalse);
      }
      for (final (path, method, query, body, bearer) in [
        (quiz.path, 'POST', null, true, true),
        (quiz.path, 'GET', 'user_id=8996', false, true),
        (quiz.path, 'GET', null, false, false),
        ('${quiz.path}/attempts', 'GET', null, false, true),
        (
          '/wp-json/jmc-mobile/v1/courses/26581/curriculum/full',
          'GET',
          null,
          false,
          true,
        ),
      ]) {
        expect(
          allowsStageALocalRead((
            path: path,
            method: method,
            query: query,
            body: body,
            bearer: bearer,
          ), 8996),
          isFalse,
        );
      }
    },
  );
}
