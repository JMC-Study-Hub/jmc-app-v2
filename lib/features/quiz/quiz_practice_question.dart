// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../courses_contract/quiz_overview.dart';

/// Local presentation data for fixture demonstrations. There are no answer keys.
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

/// Selections belong to this widget and are discarded when it is disposed.
class QuizPracticeQuestionCard extends StatefulWidget {
  const QuizPracticeQuestionCard({super.key, required this.question});

  final QuizPracticeQuestion question;

  @override
  State<QuizPracticeQuestionCard> createState() =>
      _QuizPracticeQuestionCardState();
}

class _QuizPracticeQuestionCardState extends State<QuizPracticeQuestionCard> {
  String? _selected;
  final _checked = <String>{};
  final _matches = <int, String?>{};
  late List<String> _ordered = List.of(widget.question.options);

  @override
  void didUpdateWidget(QuizPracticeQuestionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.question != widget.question) {
      _selected = null;
      _checked.clear();
      _matches.clear();
      _ordered = List.of(widget.question.options);
    }
  }

  @override
  Widget build(BuildContext context) {
    final question = widget.question;
    final theme = Theme.of(context);
    final instructions = switch (question.kind) {
      QuizQuestionKind.singleChoice => 'Choose one option.',
      QuizQuestionKind.multipleChoice => 'Choose all applicable options.',
      QuizQuestionKind.matching => 'Choose a match for each item.',
      QuizQuestionKind.ordering =>
        'Use the arrow buttons to reorder the items.',
    };
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Card(
              color: JmcColors.paleLemon,
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text('Practice preview', style: theme.textTheme.labelLarge),
                    Semantics(
                      header: true,
                      child: Text(
                        question.prompt,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    Text(instructions),
                  ],
                ),
              ),
            ),
            switch (question.kind) {
              QuizQuestionKind.singleChoice => RadioGroup<String>(
                groupValue: _selected,
                onChanged: (value) => setState(() => _selected = value),
                child: Column(
                  spacing: 8,
                  children: [
                    for (final option in question.options)
                      _ChoiceCard(
                        selected: _selected == option,
                        child: RadioListTile<String>(
                          value: option,
                          selected: _selected == option,
                          title: Text(option),
                        ),
                      ),
                  ],
                ),
              ),
              QuizQuestionKind.multipleChoice => Column(
                spacing: 8,
                children: [
                  for (final option in question.options)
                    _ChoiceCard(
                      selected: _checked.contains(option),
                      child: CheckboxListTile(
                        value: _checked.contains(option),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(option),
                        onChanged: (value) => setState(() {
                          if (value == true) {
                            _checked.add(option);
                          } else {
                            _checked.remove(option);
                          }
                        }),
                      ),
                    ),
                ],
              ),
              QuizQuestionKind.matching => _matching(question),
              QuizQuestionKind.ordering => _ordering(),
            },
          ],
        ),
      ),
    );
  }

  Widget _matching(QuizPracticeQuestion question) => Column(
    spacing: 12,
    children: [
      for (var i = 0; i < question.matchingPrompts.length; i++)
        DropdownButtonFormField<String>(
          key: ValueKey((question, i)),
          initialValue: _matches[i],
          isExpanded: true,
          decoration: InputDecoration(
            labelText: question.matchingPrompts[i],
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
          hint: const Text('Choose a match'),
          items: [
            for (final option in question.options)
              DropdownMenuItem(value: option, child: Text(option)),
          ],
          onChanged: (value) => setState(() => _matches[i] = value),
        ),
    ],
  );

  Widget _ordering() => Column(
    spacing: 8,
    children: [
      for (var i = 0; i < _ordered.length; i++)
        Card(
          key: ValueKey(_ordered[i]),
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: Text('${i + 1}'),
            title: Text(_ordered[i]),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Move ${_ordered[i]} up',
                  onPressed: i == 0 ? null : () => _move(i, i - 1),
                  icon: const Icon(Icons.keyboard_arrow_up),
                ),
                IconButton(
                  tooltip: 'Move ${_ordered[i]} down',
                  onPressed: i == _ordered.length - 1
                      ? null
                      : () => _move(i, i + 1),
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ],
            ),
          ),
        ),
    ],
  );

  void _move(int from, int to) => setState(() {
    final option = _ordered.removeAt(from);
    _ordered.insert(to, option);
  });
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.selected, required this.child});

  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: selected ? JmcColors.paleLemon : JmcColors.white,
    child: child,
  );
}
