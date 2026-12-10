// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'consumption_only.dart';
import 'course.dart';
import 'course_contract_presentation.dart';
import 'course_curriculum.dart';
import 'course_details_metadata.dart';
import 'course_discovery_tile.dart' show courseRatingLabel;
import 'course_thumbnail.dart';
import 'public_course_html.dart';
import 'wordpress_course_description.dart';

class CourseDetailsPage extends StatelessWidget {
  const CourseDetailsPage({
    super.key,
    required this.course,
    this.syntheticMetadata,
    this.curriculum = const [],
    this.curriculumViewer = CurriculumViewer.guest,
    this.contract,
    this.fixtureAccess,
    this.paid = false,
    this.guestDemo = false,
    this.nativeMetadata,
    this.wordpressDescription,
    this.showPublicThumbnail = true,
  });

  const CourseDetailsPage.local({
    super.key,
    required this.contract,
    this.fixtureAccess,
  }) : course = null,
       syntheticMetadata = null,
       curriculum = const [],
       curriculumViewer = CurriculumViewer.guest,
       paid = false,
       guestDemo = false,
       nativeMetadata = null,
       wordpressDescription = null,
       showPublicThumbnail = true;

  final Course? course;
  final CourseDetailsMetadata? syntheticMetadata;
  final List<FixtureTopic> curriculum;
  final CurriculumViewer curriculumViewer;
  final CourseContractPresentation? contract;
  final Widget? fixtureAccess;
  final bool paid;
  final bool guestDemo;
  final Future<CourseDetailsMetadata?>? nativeMetadata;
  final Future<WordPressCourseDescription?>? wordpressDescription;
  final bool showPublicThumbnail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = contract?.details;
    final local = course == null;
    final outline = contract?.outline;
    final publicDetails = details?.data;
    final categories =
        publicDetails?.categories ?? _labels(course?.categories ?? const []);
    final tags = publicDetails?.tags ?? _labels(course?.tags ?? const []);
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
              child: CourseThumbnail(
                course: showPublicThumbnail ? course : null,
                placeholder: Icon(
                  Icons.image_not_supported_outlined,
                  size: 40,
                  color: theme.colorScheme.onSecondaryContainer,
                  semanticLabel: 'Course image placeholder',
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (details != null) ...[
              Text(
                local
                    ? 'Controlled local synthetic course 26539'
                    : 'Synthetic contract fixtures',
                style: theme.textTheme.labelLarge,
              ),
              if (details.data == null)
                Text(
                  _sectionMessage(
                    'Course details',
                    details.state,
                    local: local,
                  ),
                ),
            ],
            Text(
              publicDetails?.title ?? course?.title ?? 'Local synthetic course',
              style: theme.textTheme.headlineSmall,
            ),
            if (course?.rating case final rating?)
              Text(courseRatingLabel(rating)),
            const SizedBox(height: 16),
            if ((paid || publicDetails?.paid == true) && fixtureAccess == null)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text(websitePurchaseInformation),
              ),
            if (categories.isNotEmpty || !guestDemo) ...[
              Text('Categories', style: theme.textTheme.titleMedium),
              Text(
                categories.isEmpty
                    ? 'No categories available.'
                    : categories.join(', '),
              ),
            ],
            if (tags.isNotEmpty || !guestDemo) ...[
              const SizedBox(height: 12),
              Text('Tags', style: theme.textTheme.titleMedium),
              Text(tags.isEmpty ? 'No tags available.' : tags.join(', ')),
            ],
            if (syntheticMetadata case final metadata?)
              _SupplementalMetadata(metadata: metadata, synthetic: true),
            if (wordpressDescription case final description?)
              FutureBuilder<WordPressCourseDescription?>(
                future: description,
                builder: (context, snapshot) {
                  final markup = snapshot.data?.publicHtml;
                  if (markup == null) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 16),
                      Text(
                        'Course description',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      PublicCourseHtml(markup: markup),
                    ],
                  );
                },
              ),
            if (nativeMetadata case final metadata?)
              FutureBuilder<CourseDetailsMetadata?>(
                future: metadata,
                builder: (context, snapshot) => snapshot.data == null
                    ? const SizedBox.shrink()
                    : _SupplementalMetadata(metadata: snapshot.requireData!),
              ),
            if (publicDetails?.description case final description?) ...[
              const SizedBox(height: 16),
              Text(description),
            ] else if (!guestDemo) ...[
              const SizedBox(height: 16),
              Text(
                local
                    ? 'Course description is unavailable.'
                    : 'Description is unavailable in the catalogue.',
              ),
            ],
            if (publicDetails != null &&
                publicDetails.advertisedPreviews.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Advertised previews', style: theme.textTheme.titleMedium),
              const Text('Preview access is unverified.'),
              for (final title in publicDetails.advertisedPreviews) Text(title),
            ],
            if (fixtureAccess != null) ...[
              const SizedBox(height: 16),
              fixtureAccess!,
            ],
            if (!guestDemo || outline != null || curriculum.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Curriculum', style: theme.textTheme.titleMedium),
              if (outline != null)
                ..._publicOutline(outline, local: local)
              else if (curriculum.isEmpty)
                const Text('Curriculum unavailable for this course.')
              else ...[
                Text('Synthetic fixture · ${curriculumViewer.label}'),
                const Text('Lesson access requires verified permissions.'),
                for (final topic in curriculum) _legacyTopic(topic, theme),
              ],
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

class _SupplementalMetadata extends StatelessWidget {
  const _SupplementalMetadata({required this.metadata, this.synthetic = false});

  final CourseDetailsMetadata metadata;
  final bool synthetic;

  @override
  Widget build(BuildContext context) {
    final sections = [
      if (metadata.duration case final duration?) ('Duration', [duration]),
      if (metadata.level case final level?) ('Course level', [level]),
      (synthetic ? 'Benefits' : 'What you will learn', metadata.benefits),
      (
        synthetic ? 'Requirements' : 'Course requirements',
        metadata.requirements,
      ),
      (
        synthetic ? 'Target audience' : 'Who this course is for',
        metadata.targetAudience,
      ),
      (
        synthetic ? 'Materials' : 'Study materials included',
        metadata.materials,
      ),
      if (metadata.priceType case final type?)
        (
          'Course access information',
          [
            switch (type) {
              NativeCoursePriceType.free => 'Free course',
              NativeCoursePriceType.paid => websitePurchaseInformation,
            },
          ],
        ),
    ].where((section) => section.$2.isNotEmpty).toList();
    if (sections.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (synthetic) ...[
          const SizedBox(height: 16),
          Text('Synthetic fixture metadata', style: theme.textTheme.labelLarge),
        ],
        for (final (label, values) in sections) ...[
          const SizedBox(height: 12),
          Text(label, style: theme.textTheme.titleMedium),
          for (final value in values) Text(value),
        ],
      ],
    );
  }
}

String _sectionMessage(
  String section,
  CourseFixtureState state, {
  required bool local,
}) {
  final label = local ? section : '$section fixture';
  return switch (state) {
    CourseFixtureState.missing => '$label is missing.',
    CourseFixtureState.invalid => '$label could not be verified.',
    CourseFixtureState.unavailable => '$label is unavailable.',
    CourseFixtureState.ready => '$label is available.',
    CourseFixtureState.connectionFailure =>
      '$label could not load over the local HTTPS connection.',
  };
}

List<Widget> _publicOutline(
  FixtureSection<List<OutlineTopicPresentation>> outline, {
  required bool local,
}) {
  final topics = outline.data;
  if (topics == null) {
    return [
      Text(_sectionMessage('Public outline', outline.state, local: local)),
    ];
  }
  if (topics.isEmpty) return [const Text('No topics in the public outline.')];
  return [
    const Text('Public outline · Access unverified'),
    for (final topic in topics)
      _TopicOutline(
        title: topic.title,
        rows: [
          if (topic.items.isEmpty) const Text('No items in this topic.'),
          for (final item in topic.items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.title),
              subtitle: Text(item.kind),
            ),
        ],
      ),
  ];
}

Widget _legacyTopic(FixtureTopic topic, ThemeData theme) {
  final lessons = [...topic.lessons]
    ..sort((first, second) => first.sequence.compareTo(second.sequence));
  return _TopicOutline(
    title: topic.title,
    rows: [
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

class _TopicOutline extends StatelessWidget {
  const _TopicOutline({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(title, style: theme.textTheme.titleSmall),
        ...rows,
      ],
    );
  }
}
