// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../catalogue/course.dart';
import '../learner/learner_presentation.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.presentation,
    this.welcomeName,
    required this.catalogue,
    this.catalogueStatus,
    required this.onNotifications,
    required this.onBrowse,
    required this.onSearch,
    required this.onCategory,
    required this.onLearning,
    required this.onTests,
    required this.onCourse,
  });

  final LearnerPresentation presentation;
  final String? welcomeName;
  final CourseCatalogue? catalogue;
  final Widget? catalogueStatus;
  final VoidCallback onNotifications;
  final VoidCallback onBrowse;
  final VoidCallback onSearch;
  final ValueChanged<String> onCategory;
  final VoidCallback onLearning;
  final VoidCallback onTests;
  final ValueChanged<Course> onCourse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = catalogue?.categoryNames ?? const <String>[];
    final courses = catalogue?.courses;
    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'JMC Study Hub',
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Notifications',
                  icon: const Icon(Icons.notifications_outlined),
                  onPressed: onNotifications,
                ),
              ],
            ),
            Text(
              welcomeName != null
                  ? 'Welcome back, $welcomeName.'
                  : switch (presentation) {
                      LearnerPresentation.guest =>
                        'Welcome. Explore as a guest.',
                      LearnerPresentation.registered =>
                        'Welcome back. Explore the course catalogue.',
                      LearnerPresentation.enrolled =>
                        'Welcome back. Explore courses and sample learning progress.',
                    },
            ),
            const SizedBox(height: 12),
            ?catalogueStatus,
            OutlinedButton.icon(
              onPressed: onSearch,
              icon: const Icon(Icons.search),
              label: const Text('Search courses'),
            ),
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Competitive exam preparation',
                      style: theme.textTheme.titleMedium,
                    ),
                    const Text('Synthetic promotion'),
                    FilledButton(
                      onPressed: onBrowse,
                      child: const Text('Browse courses'),
                    ),
                  ],
                ),
              ),
            ),
            _HomeSection(
              title: 'Explore by category',
              children: [
                if (catalogueStatus == null) const Text('Catalogue fixtures'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final category in categories)
                      ActionChip(
                        label: Text(category),
                        onPressed: () => onCategory(category),
                      ),
                  ],
                ),
              ],
            ),
            _HomeSection(
              title: 'Quick access',
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: onLearning,
                      child: const Text('My Learning'),
                    ),
                    OutlinedButton(
                      onPressed: onTests,
                      child: const Text('Tests'),
                    ),
                  ],
                ),
              ],
            ),
            if (presentation == LearnerPresentation.enrolled) ...[
              _HomeSection(
                title: 'My Enrolled Courses',
                children: [
                  const Text('Synthetic learning data'),
                  for (final course in syntheticLearnerCourses)
                    ListTile(
                      title: Text(course.title),
                      subtitle: Text(
                        'Sample progress ${course.progressPercent}%',
                      ),
                    ),
                ],
              ),
              const _HomeSection(
                title: 'Continue Learning',
                children: [
                  Text('Unavailable in this fixture.'),
                  FilledButton(
                    onPressed: null,
                    child: Text('Continue Learning'),
                  ),
                ],
              ),
            ],
            _HomeSection(
              title: 'Discover New Courses',
              children: [
                if (catalogueStatus == null) const Text('Catalogue fixtures'),
                if (courses != null && courses.isEmpty)
                  Text(
                    catalogue!.isPartial
                        ? 'No courses returned on the first page.'
                        : 'No courses available.',
                  ),
                for (final course in courses?.take(3) ?? const <Course>[])
                  Card(
                    child: ListTile(
                      title: Text(course.title),
                      onTap: () => onCourse(course),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeSection extends StatelessWidget {
  const _HomeSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        ...children,
      ],
    ),
  );
}
