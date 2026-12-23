// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../courses_contract/quiz_attempt.dart';
import '../courses_contract/quiz_overview.dart';

class QuizPracticeQuestion {
  const QuizPracticeQuestion({
    required this.kind,
    required this.prompt,
    required this.options,
    this.matchingPrompts = const [],
  });

  final QuizQuestionKind kind;
  final String prompt;
  final List<String> options;
  final List<String> matchingPrompts;
}

class QuizPracticeQuestionCard extends StatefulWidget {
  const QuizPracticeQuestionCard({super.key, required this.question});
  final QuizPracticeQuestion question;

  @override
  State<QuizPracticeQuestionCard> createState() =>
      _QuizPracticeQuestionCardState();
}

class _QuizPracticeQuestionCardState extends State<QuizPracticeQuestionCard> {
  Object? _answer;

  @override
  void didUpdateWidget(QuizPracticeQuestionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.question != widget.question) _answer = null;
  }

  @override
  Widget build(BuildContext context) {
    final question = widget.question;
    return QuizQuestionCard(
      question: (
        id: 0,
        required: false,
        kind: question.kind,
        title: question.prompt,
        description: '',
        instruction: switch (question.kind) {
          QuizQuestionKind.singleChoice => 'Choose one option.',
          QuizQuestionKind.multipleChoice => 'Choose all applicable options.',
          QuizQuestionKind.matching => 'Choose a match for each item.',
          QuizQuestionKind.ordering =>
            'Use the arrow buttons to reorder the items.',
        },
        options: [
          for (final label in question.options) (id: label, text: label),
        ],
        left: [
          for (final label in question.matchingPrompts)
            (id: label, text: label),
        ],
      ),
      practice: true,
      answer: _answer,
      onChanged: (answer) => setState(() => _answer = answer),
    );
  }
}

class QuizQuestionCard extends StatelessWidget {
  const QuizQuestionCard({
    super.key,
    required this.question,
    required this.answer,
    required this.onChanged,
    this.practice = false,
  });
  final QuizQuestion question;
  final Object? answer;
  final ValueChanged<Object?>? onChanged;
  final bool practice;

  String get _kind => switch (question.kind) {
    QuizQuestionKind.singleChoice => 'Single Choice',
    QuizQuestionKind.multipleChoice => 'Multiple Choice',
    QuizQuestionKind.matching => 'Matching',
    QuizQuestionKind.ordering => 'Ordering',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(
                      practice ? 'Practice preview' : _kind,
                      style: theme.textTheme.labelLarge,
                    ),
                    Semantics(
                      header: true,
                      child: Text(
                        question.title,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    if (question.description.isNotEmpty)
                      Text(question.description),
                    Text(question.instruction),
                  ],
                ),
              ),
            ),
            switch (question.kind) {
              QuizQuestionKind.singleChoice => _single(),
              QuizQuestionKind.multipleChoice => _multiple(),
              QuizQuestionKind.matching => _matching(),
              QuizQuestionKind.ordering => _ordering(),
            },
          ],
        ),
      ),
    );
  }

  List<String> get _selectedIds =>
      answer is List<String> ? answer! as List<String> : const [];

  Widget _single() {
    final selected = _selectedIds.firstOrNull;
    return RadioGroup<String>(
      groupValue: selected,
      onChanged: (value) => onChanged?.call(value == null ? null : [value]),
      child: Column(
        spacing: 8,
        children: [
          for (final option in question.options)
            _ChoiceCard(
              selected: selected == option.id,
              child: RadioListTile<String>(
                enabled: onChanged != null,
                value: option.id,
                title: Text(option.text),
              ),
            ),
        ],
      ),
    );
  }

  Widget _multiple() => Column(
    spacing: 8,
    children: [
      for (final option in question.options)
        _ChoiceCard(
          selected: _selectedIds.contains(option.id),
          child: CheckboxListTile(
            value: _selectedIds.contains(option.id),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(option.text),
            onChanged: onChanged == null
                ? null
                : (checked) {
                    final ids = _selectedIds.toSet();
                    if (checked == true) {
                      ids.add(option.id);
                    } else {
                      ids.remove(option.id);
                    }
                    onChanged!(ids.isEmpty ? null : ids.toList());
                  },
          ),
        ),
    ],
  );

  Widget _matching() {
    final pairs = answer is Map<String, String>
        ? answer! as Map<String, String>
        : <String, String>{};
    return Column(
      spacing: 12,
      children: [
        for (final left in question.left)
          DropdownButtonFormField<String>(
            key: ValueKey((left.id, pairs[left.id])),
            initialValue: pairs[left.id],
            isExpanded: true,
            itemHeight: null,
            selectedItemBuilder: (context) => [
              for (final option in question.options)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    option.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            decoration: InputDecoration(
              label: Text(
                left.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              suffixIcon: pairs.containsKey(left.id) && onChanged != null
                  ? IconButton(
                      tooltip: 'Clear match for ${left.text}',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        final updated = {...pairs}..remove(left.id);
                        onChanged!(updated.isEmpty ? null : updated);
                      },
                    )
                  : null,
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
            hint: const Text('Choose a match'),
            items: [
              for (final option in question.options)
                DropdownMenuItem(
                  value: option.id,
                  enabled:
                      pairs[left.id] == option.id ||
                      !pairs.containsValue(option.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(option.text),
                  ),
                ),
            ],
            onChanged: onChanged == null
                ? null
                : (value) {
                    if (value != null &&
                        (pairs[left.id] == value ||
                            !pairs.containsValue(value))) {
                      onChanged!({...pairs, left.id: value});
                    }
                  },
          ),
      ],
    );
  }

  Widget _ordering() {
    final labels = {
      for (final option in question.options) option.id: option.text,
    };
    final ordered = [
      ..._selectedIds,
      for (final id in labels.keys)
        if (!_selectedIds.contains(id)) id,
    ];
    void move(int from, int to) {
      final updated = [...ordered];
      final moved = updated.removeAt(from);
      updated.insert(to, moved);
      onChanged?.call(updated);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: ordered.length,
          onReorderItem: (from, to) {
            if (onChanged != null) move(from, to);
          },
          itemBuilder: (context, index) {
            final id = ordered[index];
            final label = labels[id]!;
            return Card(
              key: ValueKey(id),
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: onChanged == null
                    ? null
                    : ReorderableDragStartListener(
                        index: index,
                        child: const Icon(Icons.drag_handle),
                      ),
                title: Text(label),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Move $label up',
                      onPressed: onChanged == null || index == 0
                          ? null
                          : () => move(index, index - 1),
                      icon: const Icon(Icons.keyboard_arrow_up),
                    ),
                    IconButton(
                      tooltip: 'Move $label down',
                      onPressed:
                          onChanged == null || index == ordered.length - 1
                          ? null
                          : () => move(index, index + 1),
                      icon: const Icon(Icons.keyboard_arrow_down),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (!practice && _selectedIds.length != ordered.length)
          OutlinedButton(
            onPressed: onChanged == null ? null : () => onChanged!(ordered),
            child: const Text('Use this order'),
          ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.selected, required this.child});
  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
    child: child,
  );
}
