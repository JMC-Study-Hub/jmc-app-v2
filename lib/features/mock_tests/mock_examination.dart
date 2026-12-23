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
  bool _leased = false, _finishing = false, _syncSuspended = false;
  // A routine autosave is not an entry, transition, or recovery operation.
  // Keep its previously verified question presentation mounted until we
  // receive the authoritative state (or the operation fails).
  bool _backgroundSave = false;
  bool get syncingAnswers => _backgroundSave;
  bool get canPresentActiveState => hasVerifiedState || _backgroundSave;
  final _syncCounts = <String, int>{};
  Map<String, int> get debugSyncCounts => Map.unmodifiable(_syncCounts);
  void _countSync(String event) {
    if (kDebugMode) {
      _syncCounts.update(event, (count) => count + 1, ifAbsent: () => 1);
    }
  }

  bool get writesAvailable =>
      !_serverWritesDisabled && repository.canWriteTest(test.id);
  String? issue;
  String? _beginIntent;
  String? _beginBytes;
  ({String kind, String bytes, int attempt, int section, int sequence})?
  _pending;
  final partialSequences = <int, List<int>>{};
  final _numericalDrafts = <int, String>{};
  final _drafts = <int, Json>{};
  Timer? _syncTimer;
  Duration? _firstDirty;
  static const saveDebounce = Duration(milliseconds: 450);
  static const maxSaveDelay = Duration(seconds: 2);
  bool get hasQueuedAnswers => _drafts.isNotEmpty;
  Future<void> _storageWrites = Future.value();
  int _pendingStorageWrites = 0;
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
      !_finishing &&
      !_syncSuspended &&
      (!busy || _backgroundSave || _pending?.kind == 'save') &&
      (hasVerifiedState || (_backgroundSave && issue == null)) &&
      _beginIntent == null &&
      (_pending == null || _pending?.kind == 'save') &&
      _draftAttempt == state?.id &&
      _draftSection == state?.sectionId &&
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
    _syncTimer?.cancel();
    _drafts.clear();
    partialSequences.clear();
    _numericalDrafts.clear();
    if (!repository.serverScoped) _afterStorageWrites(storage.clear).ignore();
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool backgroundSave = false,
  }) async {
    if (!authorized || busy) return;
    if (!_leased) {
      final student = actor;
      if (student == null || !repository.claimExamination(student, test.id)) {
        issue = 'MUTATION_BUSY';
        _notify();
        return;
      }
      _leased = true;
    }
    // Set this before notifying, including the interval before a sequence
    // is assigned. It is only set by the scheduler for a verified attempt.
    _backgroundSave = backgroundSave;
    if (backgroundSave) _countSync('background_started');
    busy = true;
    final operation = _operation = Completer<void>();
    issue = null;
    _notify();
    try {
      await _load();
      if (authorized) await action();
    } on MockFailure catch (failure) {
      if (_backgroundSave) _countSync('background_failure');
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
      _backgroundSave = false;
      busy = false;
      _operation = null;
      operation.complete();
      _notify();
      _scheduleSync();
    }
  }

  Future<void> _load() async {
    if (_loaded) return;
    final raw = await storage.read();
    if (!authorized) return;
    if (raw != null) {
      final data = object(jsonDecode(raw));
      if (data['origin'] != repository.origin ||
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
        if (data['drafts'] case final Json drafts) {
          for (final entry in drafts.entries) {
            final id = int.parse(entry.key);
            final item = object(entry.value);
            if (positive(item, 'test_question_id') != id)
              throw const FormatException('Wrong draft question');
            _drafts[id] = item;
          }
          if (_drafts.values.any(
            (item) => item.keys.any(
              (key) => key != 'visited' && key != 'test_question_id',
            ),
          ))
            _firstDirty = _elapsed();
        }
      }
    }
    _loaded = true;
  }

  int? _draftAttempt, _draftSection;

  Future<void> _afterStorageWrites(Future<void> Function() action) {
    _pendingStorageWrites++;
    final write = _storageWrites.then((_) => action()).whenComplete(() {
      _pendingStorageWrites--;
    });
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
      'drafts': {
        for (final entry in _drafts.entries) '${entry.key}': entry.value,
      },
      if (pending != null)
        'pending': {
          'kind': pending.kind,
          'attempt': pending.attempt,
          'section': pending.section,
          'sequence': pending.sequence,
          'bytes': pending.bytes,
        },
    }, origin: repository.origin);
    await _afterStorageWrites(() => storage.write(snapshot));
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

  MockResponse? presentationResponse(int id) =>
      _response(id, includeDraft: true);

  MockResponse? _response(int id, {required bool includeDraft}) {
    final remote = state?.responses[id];
    if (_draftAttempt != state?.id || _draftSection != state?.sectionId)
      return remote;
    Json? assigned;
    if (_pending case final operation?
        when operation.kind == 'save' &&
            operation.section == state?.sectionId) {
      for (final value in field<List<Object?>>(
        object(jsonDecode(operation.bytes)),
        'items',
      )) {
        final item = object(value);
        if (item['test_question_id'] == id) assigned = item;
      }
    }
    final draft = includeDraft ? _drafts[id] : null;
    if (assigned == null && draft == null) return remote;
    final overlay = <String, Object?>{...?assigned, ...?draft};
    return MockResponse({
      'selected': overlay['selected'] ?? remote?.selected ?? <int>[],
      'text': overlay['text'] ?? remote?.text ?? '',
      'marked': (overlay['marked'] ?? remote?.marked ?? false) == true ? 1 : 0,
      'visited': (overlay['visited'] ?? remote?.visited ?? false) == true
          ? 1
          : 0,
      'time': remote?.seconds ?? 0,
    });
  }

  bool _matchesField(String key, Object? value, MockResponse? response) =>
      switch (key) {
        'selected' => listEquals(
          (value as List).cast<int>(),
          response?.selected ?? const <int>[],
        ),
        'text' => value == (response?.text ?? ''),
        'marked' => value == (response?.marked ?? false),
        'visited' => value == (response?.visited ?? false),
        _ => false,
      };

  void queueEdit(int id, Json change) {
    if (!editing) return;
    final current = state!;
    final question = current.questions.where((q) => q.id == id).firstOrNull;
    final item = {'test_question_id': id, ...change};
    if (question == null || !question.accepts(item)) return;
    final previous = presentationResponse(id);
    final removedNumeric =
        change.containsKey('text') && _numericalDrafts.remove(id) != null;
    final removedPartial =
        change.containsKey('text') && partialSequences.remove(id) != null;
    if (change.entries.every(
      (entry) => _matchesField(entry.key, entry.value, previous),
    )) {
      if (removedNumeric || removedPartial) _saveDraft();
      return;
    }
    final remote = _response(id, includeDraft: false);
    final draft = {...?_drafts[id], ...item}
      ..removeWhere(
        (key, value) =>
            key != 'test_question_id' && _matchesField(key, value, remote),
      );
    if (draft.length == 1) {
      _drafts.remove(id);
    } else {
      _drafts[id] = draft;
    }
    if (_drafts.values.any(
      (item) =>
          item.keys.any((key) => key != 'visited' && key != 'test_question_id'),
    )) {
      _firstDirty ??= _elapsed();
    } else {
      _firstDirty = null;
    }
    _saveDraft();
    _scheduleSync();
  }

  void _saveDraft() {
    _notify();
    unawaited(
      _persist().onError((Object _, StackTrace _) {
        issue = 'DRAFT_STORAGE_UNAVAILABLE';
        _notify();
      }),
    );
  }

  void selectQuestion(int id) {
    if (!editing || state?.questions.any((q) => q.id == id) != true) return;
    selectedQuestion = id;
    queueEdit(id, {'visited': true});
    _notify();
  }

  void suspendSync(bool suspended) {
    _syncSuspended = suspended;
    _scheduleSync();
  }

  void _scheduleSync() {
    _syncTimer?.cancel();
    if (_firstDirty == null ||
        !editing ||
        busy ||
        _pending != null ||
        _drafts.isEmpty ||
        issue == 'DRAFT_STORAGE_UNAVAILABLE')
      return;
    final remaining = maxSaveDelay - (_elapsed() - _firstDirty!);
    final delay = remaining < saveDebounce ? remaining : saveDebounce;
    _syncTimer = Timer(delay, () {
      // A timer can fire after session, deadline or capability changes.
      if (!editing ||
          busy ||
          _pending != null ||
          !hasVerifiedState ||
          issue == 'DRAFT_STORAGE_UNAVAILABLE')
        return;
      unawaited(_run(_flushNext, backgroundSave: true));
    });
  }

  Future<void> _flushNext() async {
    final current = state;
    if (current == null ||
        !authorized ||
        _syncSuspended ||
        !writesAvailable ||
        !hasVerifiedState ||
        _pending != null ||
        !current.saveEnabled ||
        overall == 0 ||
        section == 0 ||
        _draftAttempt != current.id ||
        _draftSection != current.sectionId ||
        _drafts.isEmpty)
      return;
    final batch = _drafts.values.take(3).toList();
    final owner = current.sections.firstWhere(
      (section) => section.id == current.sectionId,
    );
    final bytes = buildSave(
      owner,
      current.nextSequence,
      selectedQuestion ?? current.questions.first.id,
      batch,
      availableQuestions: current.questions,
    );
    _pending = (
      kind: 'save',
      bytes: bytes,
      attempt: current.id,
      section: owner.id,
      sequence: current.nextSequence!,
    );
    _countSync('batch_assigned');
    for (final item in batch) {
      _drafts.remove(item['test_question_id']);
    }
    if (_drafts.isEmpty) _firstDirty = null;
    await _persist();
    if (authorized && !_syncSuspended && overall > 0 && section > 0)
      await _dispatchSave();
  }

  Future<void> open({required bool resume}) => _run(() async {
    if (_pending != null) {
      await _reconcile(allowSaveReplay: !repository.serverScoped);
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
    final sectionRemaining = value.sections.length > 1
        ? value.remaining
        : value.sectionRemaining ?? value.remaining;
    _sectionMs = max(
      0,
      min(
        sectionRemaining * 1000 - latency,
        sameSection ? _sectionMs - age : sectionRemaining * 1000,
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
    if (_drafts.isEmpty ||
        (_draftAttempt == value.id && _draftSection == value.sectionId)) {
      _draftAttempt = value.id;
      _draftSection = value.sectionId;
    }
    if (value.sections.isNotEmpty) {
      final available = value.questions;
      if (!sameSection || !available.any((q) => q.id == selectedQuestion))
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

  Future<void> refresh({
    bool reconcileExpiry = true,
    bool allowSaveReplay = true,
  }) => _run(() async {
    if (_pending != null) {
      await _reconcile(
        allowSaveReplay: allowSaveReplay || !repository.serverScoped,
      );
    } else if (_beginIntent != null) {
      await _recoverBegin(await repository.overview(test.id));
    } else if (state case final current?) {
      await _sampleState(() => repository.attempt(current.id));
    }
    if (!reconcileExpiry ||
        !writesAvailable ||
        _pending != null ||
        _beginIntent != null)
      return;
    if (authorized && state?.refreshRequired == true) {
      final fresh = await repository.overview(test.id);
      if (fresh.active &&
          fresh.operations &&
          authorized &&
          fresh.used == state?.number) {
        await _sampleState(
          () => repository.begin(fresh, resume: true, language: 'en'),
        );
      }
    }
    if (state?.refreshRequired == true) issue = 'REFRESH_REQUIRED';
  });

  Future<void> setPartialSequence(int slot, List<int> ids) async {
    if (!editing) return;
    final question = state?.questions.where((q) => q.id == slot).firstOrNull;
    if (question == null ||
        question.kind != MockQuestionKind.sequence ||
        ids.length != ids.toSet().length ||
        !question.options.map((option) => option.id).toSet().containsAll(ids)) {
      return;
    }
    partialSequences[slot] = List.of(ids);
    _notify();
    try {
      await _persist();
    } catch (_) {
      issue = 'DRAFT_STORAGE_UNAVAILABLE';
      _notify();
    }
  }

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
    final ownerSection = current.sections.firstWhere(
      (section) => section.id == current.sectionId,
    );
    if (_numericalDrafts.entries.any(
      (draft) => !items.any(
        (item) =>
            item['test_question_id'] == draft.key &&
            (item['text'] == draft.value || item['text'] == ''),
      ),
    ))
      return;
    final bytes = buildSave(
      ownerSection,
      seq,
      currentId,
      items,
      availableQuestions: current.questions,
    );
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
    List<Json> items, {
    List<MockQuestion>? availableQuestions,
  }) {
    final questions = {
      for (final q in availableQuestions ?? section.questions) q.id: q,
    };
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
    if ((repository.serverScoped || state?.sectionId == pending.section) &&
        state?.finished != true &&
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
        final id = item['test_question_id'];
        if (!_drafts.containsKey(id) && _numericalDrafts[id] == item['text'])
          _numericalDrafts.remove(id);
        if (!repository.serverScoped) partialSequences.remove(id);
      }
    }
    acknowledgedSaveSequence = pending.sequence;
    _countSync('save_verified');
    _pending = null;
    await _persist();
  }

  Future<void> finish({required bool submit}) async {
    if (_finishing || !authorized || _syncSuspended) return;
    _finishing = true;
    _syncTimer?.cancel();
    _notify();
    try {
      await settled;
      if (!authorized || _syncSuspended) return;
      await _run(() => _finish(submit: submit));
    } finally {
      _finishing = false;
      _notify();
      _scheduleSync();
    }
  }

  Future<void> _finish({required bool submit}) async {
    while (_drafts.isNotEmpty && _pending == null) {
      final before = _drafts.length;
      await _flushNext();
      if (!authorized || _drafts.length >= before) return;
    }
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
    if (authorized && overall > 0 && section > 0) await _dispatchFinish();
  }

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

  Future<void> _reconcile({required bool allowSaveReplay}) async {
    final pending = _pending!;
    await _sampleState(() => repository.attempt(pending.attempt));
    if (!authorized) return;
    final current = state!;
    if (pending.kind == 'save') {
      if (current.finished) return;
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
        if (allowSaveReplay) await _dispatchSave();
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
    } else if (!repository.serverScoped &&
        current.sectionId == pending.section &&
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
    _syncTimer?.cancel();
    _disposed = true;
    repository.session.removeListener(_sessionChanged);
    if (_leased && !busy && _pendingStorageWrites == 0) {
      repository.releaseExamination(actor!, test.id);
    } else if (_leased) {
      unawaited(
        settled.then((_) => _storageWrites).whenComplete(() {
          repository.releaseExamination(actor!, test.id);
        }),
      );
    }
    super.dispose();
  }
}
