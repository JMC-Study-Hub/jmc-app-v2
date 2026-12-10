// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/debug_local_https_transport.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../student_resources/resource_page.dart';
import 'local_course_client.dart';

class LocalPublicCataloguePage extends StatefulWidget {
  const LocalPublicCataloguePage({
    super.key,
    required this.get,
    required this.onSyntheticCourse,
  });

  static const route = (
    path: '${CoursesRequest.namespace}/courses',
    method: 'GET',
    query: 'page=1&per_page=20',
    bearer: false,
    body: false,
  );

  final LocalCourseGet get;
  final VoidCallback onSyntheticCourse;

  @override
  State<LocalPublicCataloguePage> createState() =>
      _LocalPublicCataloguePageState();
}

class _LocalPublicCataloguePageState extends State<LocalPublicCataloguePage> {
  late final _catalogue = _load();

  Future<PublicCatalogueResponse?> _load() async {
    final route = LocalPublicCataloguePage.route;
    final json = await widget.get(
      Uri.https(localCoursesHost, route.path, const {
        'page': '1',
        'per_page': '20',
      }),
    );
    final response = CoursesFixtureAdapter.decoded(
      200,
      json,
    ).publicCatalogue(page: 1, perPage: 20);
    return switch (response) {
      CoursesSuccess<PublicCatalogueResponse>(:final data) => data,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PublicCatalogueResponse?>(
    future: _catalogue,
    builder: (context, snapshot) {
      final data = snapshot.data;
      return ResourcePage(
        title: 'Local public catalogue',
        children: [
          if (snapshot.connectionState != ConnectionState.done)
            const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Loading local public courses',
              ),
            )
          else if (data == null)
            const Text('Local public catalogue is unavailable.')
          else ...[
            Text('Page 1: ${data.items.length} courses'),
            if (data.items.isEmpty)
              const Text('No courses returned on this page.'),
            for (final course in data.items)
              ListTile(
                title: Text(course.title),
                subtitle: course.categories.isEmpty
                    ? null
                    : Text(
                        course.categories.map((term) => term.name).join(', '),
                      ),
                onTap: course.id == localSyntheticCourseId
                    ? widget.onSyntheticCourse
                    : null,
              ),
          ],
        ],
      );
    },
  );
}
