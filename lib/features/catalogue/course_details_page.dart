// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'course.dart';

class CourseDetailsPage extends StatelessWidget {
  const CourseDetailsPage({super.key, required this.course});

  final Course course;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = _labels(course.categories);
    final tags = _labels(course.tags);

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
            const SizedBox(height: 16),
            const Text(
              'Description, curriculum, and other course details are unavailable in the catalogue.',
            ),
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
