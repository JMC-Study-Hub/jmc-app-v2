import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_local/controlled_accounts_repository.dart'
    show localQuizStudentId;
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/quiz_overview.dart';
import 'session_courses_repository.dart';

const localQuizCourseId = 26551;
const localQuizId = 26553;

final class LocalQuizRepository {
  LocalQuizRepository({required this.session, required JsonRequest request})
    : _courses = SessionCoursesRepository(
        session: session,
        origin: Uri.https(localCoursesHost),
        request: request,
        allowsStudent: (id) => id == localQuizStudentId,
      );

  final FixtureSessionController session;
  final SessionCoursesRepository _courses;
  static final _overview = CoursesRequests.quizOverview(
    localQuizCourseId,
    localQuizId,
  );

  static DebugLocalRoute get overviewRoute => (
    path: _overview.route,
    method: 'GET',
    query: null,
    bearer: true,
    body: false,
  );

  bool get isApprovedStudent =>
      session.presentation.identity?.id == localQuizStudentId;

  Future<AccountsResult<QuizOverview>?> overview() async {
    final authorization = session.authorizationContext;
    if (!isApprovedStudent || authorization == null) return null;
    final result = await _courses.readProtected(
      _overview,
      reportDependencyFailure: false,
    );
    return isApprovedStudent && authorization == session.authorizationContext
        ? result
        : null;
  }

  void dispose() => _courses.dispose();
}
