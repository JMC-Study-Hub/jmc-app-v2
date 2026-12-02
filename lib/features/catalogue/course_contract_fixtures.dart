import '../courses_contract/course_fixture_adapter.dart';
import 'course_contract_presentation.dart';

/// Local catalogue card 1 is associated with synthetic contract course 101.
/// The handoff examples are adapted to the card's algebra subject.
const courseContractFixtures = <int, CourseContractFixture>{
  1: (
    catalogueSlug: 'algebra-and-functions',
    courseId: 101,
    details: CoursesFixtureResponse(200, '''
{
  "success": true,
  "data": {
    "id": 101,
    "title": "Algebra & Functions",
    "slug": "algebra-and-functions",
    "thumbnail_url": null,
    "categories": [{"id": 5, "name": "Mathematics", "slug": "mathematics"}],
    "tags": [{"id": 6, "name": "Algebra", "slug": "algebra"}],
    "pricing": null,
    "description_html": "<p>Practice reading equations &amp; recognizing function patterns.</p>",
    "previews": [{"id": 201, "title": "Reading an equation", "access_mode": "preview"}]
  },
  "meta": {"request_id": "fixture-details-101"}
}
'''),
    outline: CoursesFixtureResponse(200, '''
{
  "success": true,
  "data": {
    "course_id": 101,
    "access_mode": "outline_only",
    "topics": [
      {"id": 151, "title": "Equations", "items": [
        {"id": 201, "title": "Reading an equation", "type": "lesson"},
        {"id": 203, "title": "Equation practice", "type": "quiz"}
      ]},
      {"id": 152, "title": "Functions", "items": [
        {"id": 202, "title": "Recognizing function patterns", "type": "lesson"}
      ]}
    ]
  },
  "meta": {"request_id": "fixture-outline-101"}
}
'''),
  ),
};
