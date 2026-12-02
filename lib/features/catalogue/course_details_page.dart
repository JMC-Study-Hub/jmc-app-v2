// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'course.dart';
import 'course_curriculum.dart';
import 'course_details_metadata.dart';

class CourseDetailsPage extends StatelessWidget {
  const CourseDetailsPage({
    super.key,
    required this.course,
    this.syntheticMetadata,
    this.curriculum = const [],
    this.curriculumViewer = CurriculumViewer.guest,
  });

  final Course course;
  final CourseDetailsMetadata? syntheticMetadata;
  final List<FixtureTopic> curriculum;
  final CurriculumViewer curriculumViewer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = _labels(course.categories);
    final tags = _labels(course.tags);
    final metadata = syntheticMetadata;
    final sections = [
      if (metadata?.duration case final String duration)
        ('Duration', [duration]),
      if (metadata?.level case final String level) ('Course level', [level]),
      if (metadata != null) ...[
        ('Benefits', metadata.benefits),
        ('Requirements', metadata.requirements),
        ('Target audience', metadata.targetAudience),
      ],
    ].where((section) => section.$2.isNotEmpty).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Course details')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              height: 144,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.image_not_supported_outlined,
                size: 40,
                color: theme.colorScheme.onSecondaryContainer,
                semanticLabel: 'Course image placeholder',
              ),
            ),
            const SizedBox(height: 16),
            Text(course.title, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 16),
            Text('Categories', style: theme.textTheme.titleMedium),
            Text(
              categories.isEmpty
                  ? 'No categories available.'
                  : categories.join(', '),
            ),
            const SizedBox(height: 12),
            Text('Tags', style: theme.textTheme.titleMedium),
            Text(tags.isEmpty ? 'No tags available.' : tags.join(', ')),
            if (sections.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Synthetic fixture metadata',
                style: theme.textTheme.labelLarge,
              ),
              for (final (label, values) in sections) ...[
                const SizedBox(height: 12),
                Text(label, style: theme.textTheme.titleMedium),
                for (final value in values) Text(value),
              ],
            ],
            const SizedBox(height: 16),
            const Text('Description is unavailable in the catalogue.'),
            const SizedBox(height: 16),
            Text('Curriculum', style: theme.textTheme.titleMedium),
            if (curriculum.isEmpty)
              const Text('Curriculum unavailable for this course.')
            else ...[
              Text('Synthetic fixture · ${curriculumViewer.label}'),
              const Text('Lesson access requires verified permissions.'),
              for (final topic in curriculum) _TopicOutline(topic: topic),
            ],
          ],
        ),
      ),
    );
  }

  List<String> _labels(List<CourseTerm> terms) => terms
      .map((term) => term.name.trim())
      .where((name) => name.isNotEmpty)
      .toList();
}

class _TopicOutline extends StatelessWidget {
  const _TopicOutline({required this.topic});

  final FixtureTopic topic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lessons = [...topic.lessons]
      ..sort((first, second) => first.sequence.compareTo(second.sequence));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(topic.title, style: theme.textTheme.titleSmall),
        for (final lesson in lessons)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              lesson.state == FixtureLessonState.unavailable
                  ? Icons.remove_circle_outline
                  : Icons.lock_outline,
              color: theme.colorScheme.primary,
            ),
            title: Text('${lesson.sequence}. ${lesson.title}'),
            subtitle: Text(lesson.state.label),
          ),
      ],
    );
  }
}
