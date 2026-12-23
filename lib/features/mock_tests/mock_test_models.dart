import 'dart:convert';

typedef Json = Map<String, Object?>;
Json object(Object? value) =>
    value is Json ? value : throw const FormatException('Expected object');
T field<T>(Json json, String key) {
  final value = json[key];
  if (!json.containsKey(key) || value is! T) throw FormatException(key);
  return value;
}

List<T> rows<T>(Json json, String key, T Function(Json) parse) =>
    field<List<Object?>>(
      json,
      key,
    ).map((value) => parse(object(value))).toList();
int positive(Json json, String key) {
  final id = field<int>(json, key);
  if (id < 1 || id > 2147483647) throw FormatException(key);
  return id;
}

String localized(Json texts, String language) =>
    (texts[language] ?? texts['en'] ?? texts.values.firstOrNull ?? '')
        as String;

final class MockTest {
  MockTest(Json data)
    : id = positive(data, 'id'),
      title = field(data, 'title'),
      type = field(data, 'type'),
      minutes = positive(data, 'duration_minutes'),
      marks = field(data, 'total_marks'),
      sectionCount = positive(data, 'section_count'),
      languages = field<List<Object?>>(data, 'languages').cast<String>(),
      availability = field(object(data['availability']), 'state'),
      opens = field(object(data['availability']), 'opens_at_utc'),
      closes = field(object(data['availability']), 'closes_at_utc'),
      used = field(data, 'attempts_used'),
      maxAttempts = field(data, 'max_attempts'),
      remaining = field(data, 'attempts_remaining'),
      active = field(data, 'active_attempt_present'),
      canStart = data['can_start_new'] == true,
      denial = field(data, 'start_denial_code'),
      resultsOpen = field(data, 'results_open'),
      releaseAt = field(data, 'result_release_at_utc'),
      operations = data['mobile_attempt_operations_enabled'] == true;
  final int id, minutes, sectionCount, used, maxAttempts;
  final int? remaining;
  final String title, type, availability;
  final String? opens, closes, denial, releaseAt;
  final num marks;
  final List<String> languages;
  final bool active, canStart, resultsOpen, operations;
}

enum MockQuestionKind {
  mcq,
  multiple_select,
  assertion_reason,
  match_following,
  sequence,
  numerical;

  bool get selects =>
      this == mcq || this == multiple_select || this == assertion_reason;
}

final class MockQuestion {
  MockQuestion(Json data)
    : id = positive(data, 'id'),
      kind = MockQuestionKind.values.byName(field(data, 'type')),
      positiveMarks = field(data, 'positive'),
      negativeMarks = field(data, 'negative'),
      passageId = field(data, 'passage_id'),
      passageOrder = field(data, 'passage_order'),
      passage = field(data, 'passage'),
      texts = object(data['texts']),
      options = rows(
        data,
        'options',
        (option) =>
            (id: positive(option, 'id'), texts: object(option['texts'])),
      ),
      choices = data.containsKey('choices')
          ? rows(
              data,
              'choices',
              (choice) => (
                key: field<String>(choice, 'key'),
                texts: object(choice['texts']),
              ),
            )
          : const [];
  final int id, passageId, passageOrder;
  final num positiveMarks, negativeMarks;
  final MockQuestionKind kind;
  final String passage;
  final Json texts;
  final List<({int id, Json texts})> options;
  final List<({String key, Json texts})> choices;

  bool accepts(Json item) {
    if (item.containsKey('selected') && item.containsKey('text')) return false;
    final ids = options.map((option) => option.id).toSet();
    if (item.containsKey('selected')) {
      final value = item['selected'];
      return kind.selects &&
          value is List &&
          value.length <= (kind == MockQuestionKind.multiple_select ? 20 : 1) &&
          value.toSet().length == value.length &&
          ids.containsAll(value);
    }
    if (!item.containsKey('text')) return true;
    final value = item['text'];
    if (kind.selects || value is! String || utf8.encode(value).length > 2048)
      return false;
    if (value.isEmpty) return true;
    if (kind == MockQuestionKind.numerical) {
      return value.length <= 40 &&
          value.trim() == value &&
          RegExp(
            r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$',
          ).hasMatch(value) &&
          double.tryParse(value)?.isFinite == true;
    }
    try {
      final decoded = jsonDecode(value);
      if (kind == MockQuestionKind.sequence) {
        return decoded is List &&
            decoded.length == ids.length &&
            decoded.toSet().length == ids.length &&
            ids.containsAll(decoded);
      }
      final mapping = object(decoded);
      return mapping.isNotEmpty &&
          mapping.keys.every((key) => ids.any((id) => '$id' == key)) &&
          choices
              .map((choice) => choice.key)
              .toSet()
              .containsAll(mapping.values) &&
          mapping.values.toSet().length == mapping.length;
    } on FormatException {
      return false;
    }
  }
}

final class MockSection {
  MockSection(Json data)
    : id = positive(data, 'id'),
      name = field(data, 'name'),
      questions = rows(data, 'questions', MockQuestion.new);
  final int id;
  final String name;
  final List<MockQuestion> questions;
}

final class MockResponse {
  MockResponse(Json data)
    : selected = field<List<Object?>>(data, 'selected').cast<int>(),
      text = field(data, 'text'),
      visited = field<int>(data, 'visited') == 1,
      marked = field<int>(data, 'marked') == 1,
      seconds = field(data, 'time');
  final List<int> selected;
  final String text;
  final bool visited, marked;
  final int seconds;
}

final class MockAttempt {
  MockAttempt(Json data)
    : id = positive(data, 'attempt_id'),
      testId = positive(data, 'test_id'),
      number = positive(data, 'attempt_number'),
      status = field(data, 'status'),
      serverTime = DateTime.parse(field(data, 'server_time_utc')),
      finished = field(data, 'finished'),
      refreshRequired = field(data, 'refresh_required'),
      saveEnabled = data['save_enabled'] == true,
      nextEnabled = data['next_section_enabled'] == true,
      submitEnabled = data['submit_enabled'] == true,
      remaining = data['remaining'] as int? ?? 0,
      sectionRemaining = data['section_remaining'] as int?,
      sectionId = data['current_section_id'] as int?,
      nextSequence = data['next_save_sequence'] as int?,
      language = data['language'] as String? ?? 'en',
      languages = (data['languages'] as List?)?.cast<String>() ?? const [],
      currentQuestion = data['current_question_id'] as int? ?? 0,
      sections =
          !data.containsKey('sections') &&
              (data['finished'] == true || data['refresh_required'] == true)
          ? const []
          : rows(data, 'sections', MockSection.new),
      responses =
          (!data.containsKey('responses') &&
                  (data['finished'] == true ||
                      data['refresh_required'] == true) ||
              data['responses'] is List && (data['responses'] as List).isEmpty)
          ? const {}
          : object(data['responses']).map(
              (key, value) =>
                  MapEntry(int.parse(key), MockResponse(object(value))),
            ) {
    if (!serverTime.isUtc ||
        !const {
          'in_progress',
          'completed',
          'auto_submitted',
        }.contains(status) ||
        finished != (status != 'in_progress') ||
        remaining < 0 ||
        (sectionRemaining != null &&
            (sectionRemaining! < 0 || sectionRemaining! > remaining)) ||
        (finished || refreshRequired) &&
            (sections.isNotEmpty ||
                responses.isNotEmpty ||
                saveEnabled ||
                nextEnabled ||
                submitEnabled)) {
      throw const FormatException('Invalid examination state');
    }
    if (!finished &&
        !refreshRequired &&
        (sections.isEmpty ||
            sections.map((section) => section.id).toSet().length !=
                sections.length ||
            !sections.any((section) => section.id == sectionId) ||
            (nextEnabled && sections.length != 1) ||
            questions.isEmpty ||
            questions.map((question) => question.id).toSet().length !=
                questions.length ||
            (currentQuestion != 0 &&
                !questions.any((question) => question.id == currentQuestion)) ||
            (saveEnabled &&
                (nextSequence == null ||
                    nextSequence! < 1 ||
                    nextSequence! > 10000)))) {
      throw const FormatException('Invalid active section');
    }
  }
  final int id, testId, number, remaining, currentQuestion;
  final int? sectionId, nextSequence, sectionRemaining;
  final DateTime serverTime;
  final String status, language;
  final List<String> languages;
  final bool finished, refreshRequired, saveEnabled, nextEnabled, submitEnabled;
  final List<MockSection> sections;
  final Map<int, MockResponse> responses;
  List<MockQuestion> get questions => [
    for (final section in sections) ...section.questions,
  ];
}

typedef MockAck = ({int attemptId, int sequence, bool replayed});

final class MockSummary {
  MockSummary(Json data)
    : score = field(data, 'score'),
      maximum = field(data, 'max_score'),
      correct = field(data, 'correct'),
      incorrect = field(data, 'incorrect'),
      unanswered = field(data, 'unanswered');
  final num score, maximum;
  final int correct, incorrect, unanswered;
  num? get percent => score.isFinite && maximum.isFinite && maximum > 0
      ? score / maximum * 100
      : null;
}

final class MockHistory {
  MockHistory(Json data)
    : id = positive(data, 'attempt_id'),
      testId = positive(data, 'test_id'),
      number = positive(data, 'attempt_number'),
      title = field(data, 'title'),
      status = field(data, 'status'),
      finished = field(data, 'finished'),
      released = field(data, 'result_available'),
      summary = data['result_available'] != true || data['summary'] == null
          ? null
          : MockSummary(object(data['summary'])) {
    if (released && !finished)
      throw const FormatException('Result is not terminal');
  }
  final int id, testId, number;
  final String title, status;
  final bool finished, released;
  final MockSummary? summary;
}

final class MockResult {
  MockResult(Json data)
    : id = positive(data, 'attempt_id'),
      testId = positive(data, 'test_id'),
      status = field(data, 'status'),
      summary = MockSummary(data),
      sections = rows(data, 'sections', MockReviewSection.new) {
    if (!const {'completed', 'auto_submitted'}.contains(status)) {
      throw const FormatException('Result is not terminal');
    }
  }
  final int id, testId;
  final String status;
  final MockSummary summary;
  final List<MockReviewSection> sections;
}

final class MockReviewSection {
  MockReviewSection(Json data)
    : id = positive(data, 'id'),
      name = field(data, 'name'),
      score = field(data, 'score'),
      correct = field(data, 'correct'),
      incorrect = field(data, 'incorrect'),
      attempted = field(data, 'attempted'),
      total = field(data, 'total_questions'),
      questions = rows(data, 'questions', MockReviewQuestion.new);
  final int id, correct, incorrect, attempted, total;
  final String name;
  final num score;
  final List<MockReviewQuestion> questions;
}

final class MockReviewQuestion {
  MockReviewQuestion(Json data)
    : id = positive(data, 'id'),
      type = field(data, 'type'),
      positiveMarks = field(data, 'positive'),
      negativeMarks = field(data, 'negative'),
      passageId = field(data, 'passage_id'),
      passageOrder = field(data, 'passage_order'),
      passage = field(data, 'passage'),
      texts = object(data['texts']),
      solutions = data['solutions'] == null ? null : object(data['solutions']),
      numericMin = data['numeric_min'],
      numericMax = data['numeric_max'],
      options = rows(
        data,
        'options',
        (row) => (
          id: positive(row, 'id'),
          key: row['key'] as String?,
          texts: object(row['texts']),
          correct: row['is_correct'] as bool?,
        ),
      ),
      response = object(data['response']);
  final int id, passageId, passageOrder;
  final String type, passage;
  final num positiveMarks, negativeMarks;
  final Json texts, response;
  final Json? solutions;
  final Object? numericMin, numericMax;
  final List<({int id, String? key, Json texts, bool? correct})> options;
}
