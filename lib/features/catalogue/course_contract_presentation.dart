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
  bool paid,
  List<String> categories,
  List<String> tags,
  String? description,
  List<String> advertisedPreviews,
});

typedef OutlineTopicPresentation = ({
  String title,
  List<({String title, String kind})> items,
});

enum CourseFixtureState {
  ready,
  missing,
  invalid,
  unavailable,
  connectionFailure,
}

typedef FixtureSection<T> = ({CourseFixtureState state, T? data});

/// Projects validated public course data into inert presentation.
class CourseContractPresentation {
  CourseContractPresentation(CourseContractFixture fixture)
    : details = switch (fixture.details) {
        final response? => readDetails(
          CoursesFixtureAdapter(response),
          fixture.courseId,
        ),
        null => (state: CourseFixtureState.missing, data: null),
      },
      outline = switch (fixture.outline) {
        final response? => readOutline(
          CoursesFixtureAdapter(response),
          fixture.courseId,
        ),
        null => (state: CourseFixtureState.missing, data: null),
      };

  const CourseContractPresentation.fromSections({
    required this.details,
    required this.outline,
  });

  final FixtureSection<CourseDetailsPresentation> details;
  final FixtureSection<List<OutlineTopicPresentation>> outline;

  static FixtureSection<CourseDetailsPresentation> readDetails(
    CoursesFixtureAdapter parser,
    int courseId,
  ) => _project(
    () => parser.details(courseId: courseId),
    (data) => (
      title: data.title,
      paid: data.pricing?.type == PricingType.paid,
      categories: _labels(data.categories),
      tags: _labels(data.tags),
      description: plainFixtureText(data.descriptionHtml),
      advertisedPreviews: List.unmodifiable(
        data.previews.map((preview) => preview.title),
      ),
    ),
  );

  static FixtureSection<List<OutlineTopicPresentation>> readOutline(
    CoursesFixtureAdapter parser,
    int courseId,
  ) => _project(
    () => parser.outline(courseId: courseId),
    (data) => List<OutlineTopicPresentation>.unmodifiable(
      data.topics.map(
        (topic) => (
          title: topic.title,
          items: List<({String title, String kind})>.unmodifiable(
            topic.items.map(
              (item) => (
                title: item.title,
                kind: item.type == CourseItemType.lesson ? 'Lesson' : 'Quiz',
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

FixtureSection<P> _project<T, P>(
  CoursesResult<T> Function() parse,
  P Function(T) present,
) {
  try {
    return switch (parse()) {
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
