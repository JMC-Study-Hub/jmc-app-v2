import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'mock_draft_storage.dart';
import 'mock_test_models.dart';
import 'mock_test_repository.dart';

final class MockExamination extends ChangeNotifier {
  MockExamination(
    this.repository,
    this.test,
    this.storage, {
    Duration Function()? elapsed,
  }) : actor = repository.session.presentation.identity?.id,
       scope = repository.session.accountScope,
       _elapsed = elapsed ?? _monotonic() {
    repository.session.addListener(_sessionChanged);
  }

  final MockTestRepository repository;
  final MockTest test;
  final MockDraftStorage storage;
  final int? actor, scope;
  final Duration Function() _elapsed;
  Duration _sample = Duration.zero;
  int _overallMs = 0, _sectionMs = 0;
  MockAttempt? state;
  MockResult? result;
  bool busy = false, _closed = false, _disposed = false, _loaded = false;
  bool hasVerifiedState = false;
  Completer<void>? _operation;
  Future<void> get settled => _operation?.future ?? Future<void>.value();
  bool _serverWritesDisabled = false;
  bool get writesAvailable =>
      !_serverWritesDisabled && repository.canWriteTest(test.id);
  String? issue;
  String? _beginIntent;
  String? _beginBytes;
  ({String kind, String bytes, int attempt, int section, int sequence})?
  _pending;
  final partialSequences = <int, List<int>>{};
  final _numericalDrafts = <int, String>{};
  Future<void> _storageWrites = Future.value();
  int? acknowledgedSaveSequence;
  bool get hasNumericalDraft => _numericalDrafts.isNotEmpty;
  String? numericalDraft(int question) => _numericalDrafts[question];
  bool get hasUnfinishedDraft =>
      hasNumericalDraft || partialSequences.isNotEmpty;
  int? selectedQuestion;

  bool get authorized =>
      !_closed &&
      !_disposed &&
      scope != null &&
      repository.session.accountScope == scope &&
      repository.session.authorizationContext != null;
  bool get awaitingReconciliation => _pending != null || _beginIntent != null;
  bool get editing =>
      authorized &&
      writesAvailable &&
      !busy &&
      hasVerifiedState &&
      !awaitingReconciliation &&
      state?.saveEnabled == true &&
      overall > 0 &&
      section > 0;
  int get overall => _seconds(_overallMs);
  int get section => _seconds(_sectionMs);
  int _seconds(int base) =>
      max(0, (base - (_elapsed() - _sample).inMilliseconds + 999) ~/ 1000);
  static Duration Function() _monotonic() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _sessionChanged() {
    if (repository.session.accountScope != scope) _revoke();
    _notify();
  }

  void _revoke() {
    if (_closed) return;
    _closed = true;
    state = null;
    result = null;
    _pending = null;
    partialSequences.clear();
    _numericalDrafts.clear();
    _afterStorageWrites(storage.clear).ignore();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!authorized || busy) return;
    busy = true;
    final operation = _operation = Completer<void>();
    issue = null;
    _notify();
    try {
      await _load();
      if (authorized) await action();
    } on MockFailure catch (failure) {
      issue = failure.code;
      if (failure.code == 'MTP_WRITE_DISABLED') {
        _serverWritesDisabled = true;
        return;
      }
      if (failure.status == 401 ||
          (failure.status == 403 && failure.code != 'RESULT_NOT_RELEASED') ||
          failure.status == 404) {
        _revoke();
      }
      final pending = _pending;
      if (pending != null &&
          authorized &&
          (failure.status == 0 ||
              failure.status == 409 ||
              failure.status >= 500)) {
        try {
          await _sampleState(() => repository.attempt(pending.attempt));
        } on MockFailure catch (readFailure) {
          if (const {401, 403, 404}.contains(readFailure.status) &&
              readFailure.code != 'RESULT_NOT_RELEASED') {
            issue = readFailure.code;
            _revoke();
          }
        }
      }
    } on PlatformException {
      issue = 'DRAFT_STORAGE_UNAVAILABLE';
    } on MissingPluginException {
      issue = 'DRAFT_STORAGE_UNAVAILABLE';
    } on FormatException {
      issue = 'UNVERIFIED_DRAFT';
    } on TypeError {
      issue = 'UNVERIFIED_DRAFT';
    } finally {
      busy = false;
      _operation = null;
      operation.complete();
      _notify();
    }
  }

  Future<void> _load() async {
    if (_loaded) return;
    final raw = await storage.read();
    if (!authorized) return;
    if (raw != null) {
      final data = object(jsonDecode(raw));
      if (data['origin'] != 'https://jmc-dev.local' ||
          data['student'] != actor ||
          data['test'] != test.id) {
        throw const FormatException('Wrong draft scope');
      }
      _beginIntent = data['begin'] as String?;
      _beginBytes = data['begin_bytes'] as String?;
      if (data['pending'] case final Json pending) {
        final kind = field<String>(pending, 'kind');
        if (!const {'save', 'next', 'submit'}.contains(kind))
          throw const FormatException();
        _pending = (
          kind: kind,
          bytes: field(pending, 'bytes'),
          attempt: positive(pending, 'attempt'),
          section: positive(pending, 'section'),
          sequence: field(pending, 'sequence'),
        );
      }
      final local = data['partial'];
      if (data['attempt'] is int && data['section'] is int) {
        _draftAttempt = data['attempt'] as int;
        _draftSection = data['section'] as int;
        if (local is Json) {
          for (final entry in local.entries) {
            partialSequences[int.parse(entry.key)] = (entry.value as List)
                .cast<int>();
          }
        }
        if (data['numerical'] case final Json numerical) {
          for (final entry in numerical.entries) {
            _numericalDrafts[int.parse(entry.key)] = entry.value as String;
          }
        }
      }
    }
    _loaded = true;
  }

  int? _draftAttempt, _draftSection;

  Future<void> _afterStorageWrites(Future<void> Function() action) {
    final write = _storageWrites.then((_) => action());
    _storageWrites = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }

  Future<void> _persist() async {
    if (!authorized || actor == null) return;
    final pending = _pending;
    final snapshot = encodeMockDraft(actor!, test.id, {
      'begin': _beginIntent,
      if (_beginBytes != null) 'begin_bytes': _beginBytes,
      'attempt': _draftAttempt,
      'section': _draftSection,
      'partial': {
        for (final entry in partialSequences.entries)
          '${entry.key}': entry.value,
      },
      'numerical': {
        for (final entry in _numericalDrafts.entries)
          '${entry.key}': entry.value,
      },
      if (pending != null)
        'pending': {
          'kind': pending.kind,
          'attempt': pending.attempt,
          'section': pending.section,
          'sequence': pending.sequence,
          'bytes': pending.bytes,
        },
    });
    await _afterStorageWrites(() async {
      if (!_closed) await storage.write(snapshot);
    });
  }

  void stageNumerical(int question, String text) {
    if (!editing) return;
    _numericalDrafts[question] = text;
    _notify();
    unawaited(
      _persist().onError((Object _, StackTrace _) {
        issue = 'DRAFT_STORAGE_UNAVAILABLE';
        _notify();
      }),
    );
  }

  Future<void> open({required bool resume}) => _run(() async {
    if (_pending != null) {
      await _reconcile();
      return;
    }
    final fresh = await repository.overview(test.id);
    if (!authorized) return;
    if (_beginIntent != null) {
      await _recoverBegin(fresh);
      return;
    }
    if (!writesAvailable || !fresh.operations) {
      issue = 'MTP_WRITE_DISABLED';
      return;
    }
    if (resume != fresh.active || (!resume && !fresh.canStart)) {
      throw const MockFailure(409, 'ATTEMPT_COUNT_CHANGED');
    }
    _beginIntent = resume ? 'resume' : 'start';
    _beginBytes = mockBeginBody(fresh, resume: resume);
    await _persist();
    if (!authorized) return;
    try {
      await _sampleState(
        () => repository.begin(fresh, resume: resume, language: 'en'),
      );
    } on MockFailure catch (failure) {
      if (const {
        'NO_ACTIVE_ATTEMPT',
        'ATTEMPT_COUNT_CHANGED',
        'INVALID_REQUEST',
        'ACCESS_DENIED',
        'MTP_WRITE_DISABLED',
      }.contains(failure.code)) {
        await _clearBegin();
      }
      rethrow;
    }
    await _clearBegin();
  });

  Future<void> _clearBegin() async {
    _beginIntent = null;
    _beginBytes = null;
    await _persist();
  }

  Future<void> _recoverBegin(MockTest fresh) async {
    final bytes = _beginBytes;
    final int number;
    if (bytes == null && fresh.active) {
      // Older journals recorded only the intent. An owned active attempt can
      // still be recovered without dispatching a start.
      number = fresh.used;
    } else if (bytes != null) {
      final body = object(jsonDecode(bytes));
      if (body['intent'] != _beginIntent ||
          body['language'] != 'en' ||
          !const {'start', 'resume'}.contains(_beginIntent)) {
        throw const FormatException('Invalid pending examination entry');
      }
      number =
          field<int>(body, 'expected_attempts_used') +
          (_beginIntent == 'start' ? 1 : 0);
    } else {
      throw const MockFailure(409, 'MUTATION_OUTCOME_UNKNOWN');
    }
    if (number <= 0 || number != fresh.used) {
      throw const MockFailure(409, 'MUTATION_OUTCOME_UNKNOWN');
    }
    final history = await repository.history();
    final matching = history.where(
      (row) => row.testId == test.id && row.number == number,
    );
    if (matching.length != 1) {
      throw const MockFailure(409, 'MUTATION_OUTCOME_UNKNOWN');
    }
    await _sampleState(() async {
      final attempt = await repository.attempt(matching.single.id);
      if (attempt.number != number) {
        throw const MockFailure(409, 'ATTEMPT_STATE_CHANGED');
      }
      return attempt;
    });
    if (authorized) await _clearBegin();
  }

  Future<void> _sampleState(Future<MockAttempt> Function() fetch) async {
    hasVerifiedState = false;
    final started = _elapsed();
    final value = await fetch();
    if (!authorized) return;
    if (value.testId != test.id || (state != null && state!.id != value.id)) {
      throw const MockFailure(409, 'ATTEMPT_STATE_CHANGED');
    }
    final received = _elapsed();
    final latency = (received - started).inMilliseconds;
    final age = (received - _sample).inMilliseconds;
    final same = state?.id == value.id;
    final sameSection = same && state?.sectionId == value.sectionId;
    _overallMs = max(
      0,
      min(
        value.remaining * 1000 - latency,
        same ? _overallMs - age : value.remaining * 1000,
      ),
    );
    _sectionMs = max(
      0,
      min(
        value.sectionRemaining * 1000 - latency,
        sameSection ? _sectionMs - age : value.sectionRemaining * 1000,
      ),
    );
    _sample = received;
    state = value;
    hasVerifiedState = true;
    if ((_draftAttempt != value.id || _draftSection != value.sectionId) &&
        hasUnfinishedDraft) {
      issue = 'SECTION_DRAFT_CLOSED';
      partialSequences.clear();
      _numericalDrafts.clear();
    }
    _draftAttempt = value.id;
    _draftSection = value.sectionId;
    if (value.sections.isNotEmpty) {
      final available = value.sections.single.questions;
      selectedQuestion = value.currentQuestion != 0
          ? value.currentQuestion
          : available.firstOrNull?.id;
      partialSequences.removeWhere((id, ids) {
        final q = available.where((question) => question.id == id).firstOrNull;
        return q == null ||
            q.kind != MockQuestionKind.sequence ||
            !q.options.map((option) => option.id).toSet().containsAll(ids) ||
            ids.length != ids.toSet().length;
      });
    }
    if (value.finished) {
      try {
        final released = await repository.result(value.id);
        if (authorized && released.testId == test.id) result = released;
      } on MockFailure catch (failure) {
        if (failure.code != 'RESULT_NOT_READY' &&
            failure.code != 'RESULT_NOT_RELEASED') {
          rethrow;
        }
        issue = failure.code;
      }
    }
  }

  Future<void> refresh({bool reconcileExpiry = true}) => _run(() async {
    if (_pending != null) {
      await _reconcile();
    } else if (_beginIntent != null) {
      await _recoverBegin(await repository.overview(test.id));
    } else if (state case final current?) {
      await _sampleState(() => repository.attempt(current.id));
    }
    if (!reconcileExpiry || !writesAvailable) return;
    for (
      var retry = 0;
      retry < 3 && authorized && state?.refreshRequired == true;
      retry++
    ) {
      if (retry != 0) await Future<void>.delayed(const Duration(seconds: 3));
      final fresh = await repository.overview(test.id);
      if (!fresh.active ||
          !fresh.operations ||
          !authorized ||
          fresh.used != state?.number)
        break;
      await _sampleState(
        () => repository.begin(fresh, resume: true, language: 'en'),
      );
    }
    if (state?.refreshRequired == true) issue = 'REFRESH_REQUIRED';
  });

  Future<void> setPartialSequence(int slot, List<int> ids) => _run(() async {
    if (_pending != null ||
        !hasVerifiedState ||
        !writesAvailable ||
        overall == 0 ||
        section == 0 ||
        state?.saveEnabled != true)
      return;
    final question = state?.sections.single.questions
        .where((q) => q.id == slot)
        .firstOrNull;
    if (question == null ||
        question.kind != MockQuestionKind.sequence ||
        ids.length != ids.toSet().length ||
        !question.options.map((option) => option.id).toSet().containsAll(ids)) {
      throw const FormatException('Invalid sequence draft');
    }
    partialSequences[slot] = List.of(ids);
    await _persist();
  });

  Future<void> save(int currentId, List<Json> items) => _run(() async {
    final current = state;
    if (!writesAvailable ||
        !hasVerifiedState ||
        _pending != null ||
        _beginIntent != null ||
        current == null ||
        !current.saveEnabled ||
        overall == 0 ||
        section == 0)
      return;
    final seq = current.nextSequence;
    final ownerSection = current.sections.single;
    if (_numericalDrafts.entries.any(
      (draft) => !items.any(
        (item) =>
            item['test_question_id'] == draft.key &&
            (item['text'] == draft.value || item['text'] == ''),
      ),
    ))
      return;
    final bytes = buildSave(ownerSection, seq, currentId, items);
    _pending = (
      kind: 'save',
      bytes: bytes,
      attempt: current.id,
      section: ownerSection.id,
      sequence: seq!,
    );
    await _persist();
    if (!authorized) return;
    await _dispatchSave();
  });

  static String buildSave(
    MockSection section,
    int? seq,
    int currentId,
    List<Json> items,
  ) {
    final questions = {for (final q in section.questions) q.id: q};
    if (seq == null ||
        seq < 1 ||
        seq > 10000 ||
        !questions.containsKey(currentId) ||
        items.length > 3)
      throw const FormatException('Invalid save context');
    final seen = <int>{};
    var elapsed = 0;
    for (final item in items) {
      final id = positive(item, 'test_question_id');
      final question = questions[id];
      if (question == null ||
          !seen.add(id) ||
          item.length < 2 ||
          item.keys.any(
            (key) => !const {
              'test_question_id',
              'text',
              'selected',
              'marked',
              'visited',
              'time_delta',
            }.contains(key),
          ) ||
          !question.accepts(item))
        throw const FormatException('Invalid save item');
      for (final key in ['visited', 'marked']) {
        if (item.containsKey(key) && item[key] is! bool)
          throw const FormatException('Invalid flag');
      }
      if (item.containsKey('time_delta')) {
        final seconds = field<int>(item, 'time_delta');
        if (seconds < 0 || seconds > 60)
          throw const FormatException('Invalid elapsed time');
        elapsed += seconds;
      }
    }
    if (elapsed > 60) throw const FormatException('Invalid elapsed time');
    return jsonEncode({
      'sequence': seq,
      'section_id': section.id,
      'current_question_id': currentId,
      'items': items,
    });
  }

  Future<void> _dispatchSave() async {
    final pending = _pending!;
    await repository.save(pending.attempt, pending.bytes, pending.sequence);
    if (!authorized) return;
    await _sampleState(() => repository.attempt(pending.attempt));
    if (!authorized) return;
    if (state?.sectionId == pending.section &&
        state?.refreshRequired != true &&
        (state?.nextSequence ?? 0) <= pending.sequence) {
      throw const MockFailure(409, 'SAVE_SEQUENCE_CHANGED');
    }
    final items = field<List<Object?>>(
      object(jsonDecode(pending.bytes)),
      'items',
    );
    for (final raw in items) {
      final item = object(raw);
      if (item.containsKey('text')) {
        partialSequences.remove(item['test_question_id']);
        _numericalDrafts.remove(item['test_question_id']);
      }
    }
    acknowledgedSaveSequence = pending.sequence;
    _pending = null;
    await _persist();
  }

  Future<void> finish({required bool submit}) => _run(() async {
    final current = state;
    if (!writesAvailable ||
        !hasVerifiedState ||
        _pending != null ||
        _beginIntent != null ||
        hasUnfinishedDraft ||
        current == null ||
        current.sectionId == null ||
        current.nextSequence == null ||
        overall == 0 ||
        section == 0 ||
        !(submit ? current.submitEnabled : current.nextEnabled))
      return;
    final sequence = current.nextSequence! - 1;
    _pending = (
      kind: submit ? 'submit' : 'next',
      bytes: MockTestRepository.transitionBody(current.sectionId!, sequence),
      attempt: current.id,
      section: current.sectionId!,
      sequence: sequence,
    );
    await _persist();
    if (authorized) await _dispatchFinish();
  });

  Future<void> _dispatchFinish() async {
    final pending = _pending!;
    await _sampleState(
      () => repository.finish(
        pending.attempt,
        submit: pending.kind == 'submit',
        exactBody: pending.bytes,
      ),
    );
    if (authorized) {
      if (state?.finished != true &&
          (pending.kind == 'submit' || state?.sectionId == pending.section)) {
        throw const MockFailure(409, 'MUTATION_OUTCOME_UNKNOWN');
      }
      _pending = null;
      await _persist();
    }
  }

  Future<void> _reconcile() async {
    final pending = _pending!;
    await _sampleState(() => repository.attempt(pending.attempt));
    if (!authorized) return;
    final current = state!;
    if (pending.kind == 'save') {
      if (!writesAvailable || !current.saveEnabled) {
        issue = 'WRITE_CAPABILITY_UNAVAILABLE';
        return;
      }
      final sequence = current.nextSequence;
      final currentContext =
          current.sectionId == pending.section && overall > 0 && section > 0;
      // After a section closes, an advanced sequence allows only the
      // adapter's byte-identical ledger acknowledgement for the old save.
      if (sequence != null &&
          (sequence > pending.sequence ||
              (currentContext && sequence == pending.sequence))) {
        await _dispatchSave();
      } else {
        throw const MockFailure(409, 'SAVE_SEQUENCE_CHANGED');
      }
      return;
    }
    if (current.finished ||
        (pending.kind == 'next' &&
            current.sectionId != pending.section &&
            !current.refreshRequired)) {
      _pending = null;
      await _persist();
    } else if (!writesAvailable ||
        !(pending.kind == 'submit'
            ? current.submitEnabled
            : current.nextEnabled)) {
      issue = 'WRITE_CAPABILITY_UNAVAILABLE';
    } else if (current.sectionId == pending.section &&
        current.nextSequence == pending.sequence + 1 &&
        overall > 0 &&
        section > 0) {
      await _dispatchFinish();
    } else {
      throw const MockFailure(409, 'MUTATION_OUTCOME_UNKNOWN');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    repository.session.removeListener(_sessionChanged);
    super.dispose();
  }
}
