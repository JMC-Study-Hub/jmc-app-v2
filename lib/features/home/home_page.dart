// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../catalogue/course.dart';
import '../catalogue/course_discovery_tile.dart';
import '../learner/learner_presentation.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.presentation,
    this.welcomeName,
    this.restoringSession = false,
    this.onSignIn,
    this.authenticatedResume,
    required this.catalogue,
    this.catalogueStatus,
    this.fixtureResume,
    required this.onBrowse,
    required this.onSearch,
    required this.onCategory,
    required this.onLearning,
    required this.onTests,
    required this.onCourse,
    this.showCourseWebsiteInformation,
    this.onArticles,
    this.articlePreview,
  });

  final LearnerPresentation presentation;
  final String? welcomeName;
  final bool restoringSession;
  final VoidCallback? onSignIn;
  final Widget? authenticatedResume;
  final CourseCatalogue? catalogue;
  final Widget? catalogueStatus;
  final Widget? fixtureResume;
  final VoidCallback onBrowse;
  final VoidCallback onSearch;
  final ValueChanged<CourseTaxonomyFilter> onCategory;
  final VoidCallback onLearning;
  final VoidCallback onTests;
  final ValueChanged<Course> onCourse;
  final bool Function(Course)? showCourseWebsiteInformation;
  final VoidCallback? onArticles;
  final Widget? articlePreview;

  @override
  Widget build(BuildContext context) {
    final categories =
        catalogue?.categoryFilters ?? const <CourseTaxonomyFilter>[];
    final courses = catalogue?.courses.take(2).toList();
    final name = welcomeName?.trim();
    final title = switch (name) {
      final name? when name.isNotEmpty => 'Welcome back, $name.',
      _ when presentation == LearnerPresentation.guest =>
        'Welcome to JMC Study Hub',
      _ => 'Welcome back',
    };
    return Scaffold(
      body: SafeArea(
        child: ListView(
          key: const PageStorageKey('home'),
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              margin: EdgeInsets.zero,
              color: JmcColors.paleLemon,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    if (presentation == LearnerPresentation.guest) ...[
                      const SizedBox(height: 6),
                      Text(
                        restoringSession
                            ? 'Checking your saved sign-in.'
                            : 'Explore courses and articles.',
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: onSearch,
                          icon: const Icon(Icons.search),
                          label: const Text('Search courses'),
                        ),
                        if (onSignIn case final signIn?)
                          FilledButton(
                            onPressed: signIn,
                            child: const Text('Sign in'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (catalogueStatus != null) ...[
              const SizedBox(height: 12),
              catalogueStatus!,
            ],
            if (fixtureResume case final resume?)
              _HomeSection(title: 'Continue learning', child: resume),
            if (authenticatedResume case final resume?)
              if (MediaQuery.disableAnimationsOf(context))
                resume
              else
                TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 180),
                  tween: Tween(begin: 0.88, end: 1),
                  builder: (_, opacity, child) =>
                      Opacity(opacity: opacity, child: child),
                  child: resume,
                ),
            _HomeSection(
              title: 'Discover New Courses',
              action: onBrowse,
              actionSemantics: 'View all courses',
              actionKey: const ValueKey('home-view-all-courses'),
              child: switch (courses) {
                final items? when items.isNotEmpty => LayoutBuilder(
                  builder: (context, constraints) {
                    final twoColumns =
                        constraints.maxWidth >= 528 &&
                        MediaQuery.textScalerOf(context).scale(16) <= 20 &&
                        items.length == 2;
                    final cards = [
                      for (final course in items)
                        CourseDiscoveryTile(
                          key: ValueKey(course.id),
                          course: course,
                          vertical: true,
                          onTap: () => onCourse(course),
                          showWebsiteInformation:
                              showCourseWebsiteInformation?.call(course) ==
                              true,
                        ),
                    ];
                    return twoColumns
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: cards.first),
                              const SizedBox(width: 12),
                              Expanded(child: cards.last),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: cards,
                          );
                  },
                ),
                _ when catalogue != null => Text(
                  catalogue!.isPartial
                      ? 'No courses returned on the first page.'
                      : 'No courses available.',
                ),
                _ => const SizedBox.shrink(),
              },
            ),
            if (categories.isNotEmpty)
              _HomeSection(
                title: 'Explore by category',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final category in categories)
                      ActionChip(
                        label: Text(category.name),
                        onPressed: () => onCategory(category),
                      ),
                  ],
                ),
              ),
            if (onArticles case final browseArticles?)
              _HomeSection(
                title: 'Articles',
                action: browseArticles,
                actionSemantics: 'View all articles',
                actionKey: const ValueKey('home-view-all-articles'),
                child: articlePreview ?? const SizedBox.shrink(),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: onLearning,
                  child: const Text('My Learning'),
                ),
                OutlinedButton(onPressed: onTests, child: const Text('Tests')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeSection extends StatelessWidget {
  const _HomeSection({
    required this.title,
    required this.child,
    this.action,
    this.actionSemantics,
    this.actionKey,
  });

  final String title;
  final Widget child;
  final VoidCallback? action;
  final String? actionSemantics;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            if (action case final onPressed?)
              Semantics(
                label: actionSemantics,
                button: true,
                onTap: onPressed,
                excludeSemantics: true,
                child: TextButton(
                  key: actionKey,
                  onPressed: onPressed,
                  child: const Text('View All'),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}
