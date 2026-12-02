import '../../shared/plain_fixture_text.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';

typedef CourseContractFixture = ({
  String catalogueSlug,
  int courseId,
  CoursesFixtureResponse? details,
  CoursesFixtureResponse? outline,
});

typedef CourseDetailsPresentation = ({
  String title,
  List<String> categories,
  List<String> tags,
  String? description,
  List<String> advertisedPreviews,
});

typedef OutlineTopicPresentation = ({
  String title,
  List<({String title, String kind})> items,
});

enum CourseFixtureState { ready, missing, invalid, unavailable }

typedef FixtureSection<T> = ({CourseFixtureState state, T? data});

/// Public presentation only. Both parsers validate against the same fixture ID.
class CourseContractPresentation {
  CourseContractPresentation(CourseContractFixture fixture)
    : details = _read(
        fixture.details,
        (adapter) => adapter.details(courseId: fixture.courseId),
        (data) => (
          title: data.title,
          categories: _labels(data.categories),
          tags: _labels(data.tags),
          description: plainFixtureText(data.descriptionHtml),
          advertisedPreviews: List.unmodifiable(
            data.previews.map((preview) => preview.title),
          ),
        ),
      ),
      outline = _read(
        fixture.outline,
        (adapter) => adapter.outline(courseId: fixture.courseId),
        (data) => List.unmodifiable(
          data.topics.map(
            (topic) => (
              title: topic.title,
              items: List<({String title, String kind})>.unmodifiable(
                topic.items.map(
                  (item) => (
                    title: item.title,
                    kind: item.type == CourseItemType.lesson
                        ? 'Lesson'
                        : 'Quiz',
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  final FixtureSection<CourseDetailsPresentation> details;
  final FixtureSection<List<OutlineTopicPresentation>> outline;
}

FixtureSection<P> _read<T, P>(
  CoursesFixtureResponse? response,
  CoursesResult<T> Function(CoursesFixtureAdapter) parse,
  P Function(T) present,
) {
  if (response == null) return (state: CourseFixtureState.missing, data: null);
  try {
    return switch (parse(CoursesFixtureAdapter(response))) {
      CoursesSuccess<T>(:final data) => (
        state: CourseFixtureState.ready,
        data: present(data),
      ),
      CoursesFailure<T>() => (
        state: CourseFixtureState.unavailable,
        data: null,
      ),
    };
  } on FormatException {
    return (state: CourseFixtureState.invalid, data: null);
  }
}

List<String> _labels(List<CourseTerm> terms) => List.unmodifiable(
  terms.map((term) => term.name.trim()).where((name) => name.isNotEmpty),
);
