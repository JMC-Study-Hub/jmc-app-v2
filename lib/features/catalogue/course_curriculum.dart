/// Presentation scenarios for fixture testing. They carry no permissions.
enum CurriculumViewer {
  guest('Guest'),
  registered('Registered, not enrolled'),
  enrolled('Enrolled');

  const CurriculumViewer(this.label);

  final String label;
}

enum FixtureLessonState {
  previewCandidate('Synthetic preview candidate · Public access unverified'),
  restricted('Restricted · Access unverified'),
  unavailable('Unavailable');

  const FixtureLessonState(this.label);

  final String label;
}

/// Synthetic outline data for Course Details, separate from catalogue DTOs.
class FixtureTopic {
  const FixtureTopic({required this.title, required this.lessons});

  final String title;
  final List<FixtureLesson> lessons;
}

class FixtureLesson {
  const FixtureLesson({
    required this.title,
    required this.sequence,
    required this.state,
  });

  final String title;
  final int sequence;
  final FixtureLessonState state;
}
