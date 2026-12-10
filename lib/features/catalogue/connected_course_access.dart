// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/connected_learner.dart';
import '../auth/connected_login.dart';
import '../courses_contract/course_responses.dart';
import '../learner/enrolled_curriculum_page.dart';
import 'course.dart';
import 'local_course_client.dart';

class ConnectedCourseAccess extends StatelessWidget {
  const ConnectedCourseAccess({
    super.key,
    required this.learner,
    required this.course,
    this.localLearningEntry = false,
  });

  final ConnectedLearner learner;
  final Course course;
  final bool localLearningEntry;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: learner.session,
    builder: (context, _) {
      final scope = learner.session.accountScope;
      if (scope == null) {
        return TextButton(
          onPressed: () => openConnectedLogin(context, learner),
          child: const Text('Sign in'),
        );
      }
      final local = learner.localLearning;
      if (local != null) {
        return localLearningEntry && course.id == localSyntheticCourseId
            ? LocalLearningActions(
                key: ValueKey((scope, course.id)),
                courseTitle: course.title,
                repository: local,
              )
            : const Text(
                'Learning access is unavailable for this course in LocalWP.',
              );
      }
      return _RemoteEntitlement(
        key: ValueKey((scope, course.id)),
        learner: learner,
        courseId: course.id,
      );
    },
  );
}

class _RemoteEntitlement extends StatefulWidget {
  const _RemoteEntitlement({
    super.key,
    required this.learner,
    required this.courseId,
  });

  final ConnectedLearner learner;
  final int courseId;

  @override
  State<_RemoteEntitlement> createState() => _RemoteEntitlementState();
}

class _RemoteEntitlementState extends State<_RemoteEntitlement> {
  Future<AccountsResult<EntitlementResponse>?>? _request;

  void _check() => setState(() {
    _request = widget.learner.courses?.entitlement(widget.courseId);
  });

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<AccountsResult<EntitlementResponse>?>(
    future: _request,
    builder: (context, snapshot) {
      final record = snapshot.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_request != null &&
              snapshot.connectionState == ConnectionState.waiting)
            const Text('Checking course access.')
          else if (widget.learner.session.accessTokenExpired)
            const Text('Refresh to check your session and course access.')
          else if (record is AccountsSuccess<EntitlementResponse>)
            Text(
              record.data.entitled
                  ? 'Course access confirmed. Learning is unavailable in this environment.'
                  : 'This account does not have access to the course.',
            )
          else if (_request != null)
            const Text('Course access could not be confirmed.'),
          OutlinedButton(
            onPressed:
                widget.learner.courses != null &&
                    snapshot.connectionState != ConnectionState.waiting
                ? _check
                : null,
            child: const Text('Check course access'),
          ),
        ],
      );
    },
  );
}
