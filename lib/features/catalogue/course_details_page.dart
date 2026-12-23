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
import 'public_course_details_repository.dart';
import '../../shared/recovery_status.dart';

class CourseDetailsPage extends StatefulWidget {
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
    this.onTaxonomy,
    this.reloadDetails,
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
       showPublicThumbnail = true,
       onTaxonomy = null,
       reloadDetails = null;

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
  final ValueChanged<CourseTaxonomyFilter>? onTaxonomy;
  final PublicCourseDetails Function()? reloadDetails;

  @override
  State<CourseDetailsPage> createState() => _CourseDetailsPageState();
}

class _CourseDetailsPageState extends State<CourseDetailsPage> {
  late var _metadata = widget.nativeMetadata;
  late var _description = widget.wordpressDescription;
  late var _initial = _settle();

  Future<void> _settle() => Future.wait<void>([
    if (_metadata case final metadata?)
      metadata.then<void>((_) {}, onError: (Object _) {}),
    if (_description case final description?)
      description.then<void>((_) {}, onError: (Object _) {}),
  ]);

  void _retry() {
    final reload = widget.reloadDetails;
    if (reload == null) return;
    final next = reload();
    setState(() {
      _metadata = next.native;
      _description = next.description;
    });
  }

  @override
  Widget build(BuildContext context) {
    final CourseDetailsPage(
      :course,
      :contract,
      :curriculum,
      :curriculumViewer,
      :fixtureAccess,
      :guestDemo,
      :onTaxonomy,
      :paid,
      :showPublicThumbnail,
      :syntheticMetadata,
    ) = widget;
    final wordpressDescription = _description;
    final nativeMetadata = _metadata;
    final theme = Theme.of(context);
    final details = contract?.details;
    final local = course == null;
    final outline = contract?.outline;
    final publicDetails = details?.data;
    final categoryTerms = course?.categories ?? const <CourseTerm>[];
    final tagTerms = course?.tags ?? const <CourseTerm>[];
    final categories = categoryTerms.isNotEmpty
        ? _labels(categoryTerms)
        : publicDetails?.categories ?? const <String>[];
    final tags = tagTerms.isNotEmpty
        ? _labels(tagTerms)
        : publicDetails?.tags ?? const <String>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Course details')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            CourseFeaturedImage(
              course: showPublicThumbnail ? course : null,
              compactFallback: true,
            ),
            const SizedBox(height: 16),
            if (details != null) ...[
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
              publicDetails?.title ?? course?.title ?? 'Course overview',
              style: theme.textTheme.headlineSmall,
            ),
            if (course?.rating case final rating?)
              Text(courseRatingLabel(rating)),
            const SizedBox(height: 16),
            if ((paid || publicDetails?.paid == true) && fixtureAccess == null)
              const _DetailSection(
                title: 'Course access information',
                icon: Icons.lock_outline,
                children: [Text(websitePurchaseInformation)],
              ),
            if (categories.isNotEmpty)
              _DetailSection(
                title: 'Categories',
                compact: true,
                icon: Icons.category_outlined,
                children: [
                  _TermChips(
                    labels: categories,
                    filters: taxonomyChoices(categoryTerms, isTag: false),
                    onSelected: onTaxonomy,
                  ),
                ],
              ),
            if (wordpressDescription case final description?)
              FutureBuilder<WordPressCourseDescription?>(
                future: description,
                builder: (context, snapshot) {
                  final markup = snapshot.data?.publicHtml;
                  if (markup == null)
                    return _loadingDetail(
                      snapshot.connectionState,
                      'Course description',
                      retry: snapshot.hasError,
                    );
                  return _DetailSection(
                    title: 'Course description',
                    icon: Icons.description_outlined,
                    children: [PublicCourseHtml(markup: markup)],
                  );
                },
              ),
            if (publicDetails?.description case final description?)
              _DetailSection(
                title: 'Course description',
                icon: Icons.description_outlined,
                children: [Text(description)],
              )
            else if (!guestDemo && wordpressDescription == null)
              _DetailSection(
                title: 'Course description',
                icon: Icons.description_outlined,
                children: [
                  Text(
                    local
                        ? 'Course description is unavailable.'
                        : 'Description is unavailable in the catalogue.',
                  ),
                ],
              ),
            if (syntheticMetadata case final metadata?)
              _SupplementalMetadata(metadata: metadata, synthetic: true),
            if (nativeMetadata case final metadata?)
              FutureBuilder<CourseDetailsMetadata?>(
                future: metadata,
                builder: (context, snapshot) => snapshot.data == null
                    ? _loadingDetail(
                        snapshot.connectionState,
                        'Course information',
                        retry: snapshot.hasError,
                      )
                    : _SupplementalMetadata(
                        metadata: snapshot.requireData!,
                        showAccess:
                            fixtureAccess == null &&
                            !paid &&
                            publicDetails?.paid != true,
                      ),
              ),
            if (tags.isNotEmpty)
              _DetailSection(
                title: 'Tags',
                compact: true,
                icon: Icons.sell_outlined,
                children: [
                  _TermChips(
                    labels: tags,
                    filters: taxonomyChoices(tagTerms, isTag: true),
                    onSelected: onTaxonomy,
                  ),
                ],
              ),
            if (publicDetails != null &&
                publicDetails.advertisedPreviews.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Advertised previews', style: theme.textTheme.titleMedium),
              const Text('Preview access is unverified.'),
              for (final title in publicDetails.advertisedPreviews) Text(title),
            ],
            if (fixtureAccess != null) ...[
              if (_description != null || _metadata != null)
                FutureBuilder<void>(
                  future: _initial,
                  builder: (context, snapshot) =>
                      snapshot.connectionState == ConnectionState.done
                      ? _DetailSection(
                          title: 'Access',
                          icon: Icons.lock_outline,
                          children: [fixtureAccess],
                        )
                      : const LoadingPulse(
                          label: 'Loading course actions',
                          child: Column(
                            spacing: 10,
                            children: [
                              LoadingShape(height: 48),
                              LoadingShape(height: 48),
                            ],
                          ),
                        ),
                )
              else
                _DetailSection(
                  title: 'Access',
                  icon: Icons.lock_outline,
                  children: [fixtureAccess],
                ),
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

  Widget _loadingDetail(
    ConnectionState state,
    String label, {
    required bool retry,
  }) {
    if (state == ConnectionState.waiting)
      return LoadingPulse(
        label: 'Loading $label',
        child: const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LoadingShape(width: 160, height: 20),
                LoadingShape(height: 12),
                LoadingShape(width: 225, height: 12),
              ],
            ),
          ),
        ),
      );
    if (retry && widget.reloadDetails != null) {
      return RecoveryStatus(
        message: '$label is temporarily unavailable.',
        onRetry: _retry,
      );
    }
    return const SizedBox.shrink();
  }

  List<String> _labels(List<CourseTerm> terms) => terms
      .map((term) => term.name.trim())
      .where((name) => name.isNotEmpty)
      .toList();
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({
    required this.title,
    required this.icon,
    required this.children,
    this.compact = false,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.only(bottom: compact ? 8 : 12),
      child: Padding(
        padding: EdgeInsets.all(compact ? 10 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                ),
              ],
            ),
            SizedBox(height: compact ? 2 : 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _TermChips extends StatelessWidget {
  const _TermChips({
    required this.labels,
    required this.filters,
    this.onSelected,
  });

  final List<String> labels;
  final List<CourseTaxonomyFilter> filters;
  final ValueChanged<CourseTaxonomyFilter>? onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      if (filters.isNotEmpty && onSelected != null)
        for (final filter in filters)
          ActionChip(
            label: Text(filter.name),
            onPressed: () => onSelected!(filter),
          )
      else
        for (final label in labels)
          Chip(
            label: Text(label),
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          ),
    ],
  );
}

class _SupplementalMetadata extends StatelessWidget {
  const _SupplementalMetadata({
    required this.metadata,
    this.synthetic = false,
    this.showAccess = true,
  });

  final CourseDetailsMetadata metadata;
  final bool synthetic;
  final bool showAccess;

  @override
  Widget build(BuildContext context) {
    final sections = [
      if (metadata.duration case final duration?)
        ('Duration', Icons.schedule, [duration]),
      if (metadata.level case final level?)
        ('Course level', Icons.bar_chart, [level]),
      (
        synthetic ? 'Benefits' : 'What you will learn',
        Icons.check_circle_outline,
        metadata.benefits,
      ),
      (
        synthetic ? 'Requirements' : 'Course requirements',
        Icons.checklist,
        metadata.requirements,
      ),
      (
        synthetic ? 'Target audience' : 'Who this course is for',
        Icons.groups_outlined,
        metadata.targetAudience,
      ),
      (
        synthetic ? 'Materials' : 'Study materials included',
        Icons.menu_book_outlined,
        metadata.materials,
      ),
      if (metadata.priceType case final type? when showAccess)
        (
          'Course access information',
          Icons.lock_outline,
          [
            switch (type) {
              NativeCoursePriceType.free => 'Free course',
              NativeCoursePriceType.paid => websitePurchaseInformation,
            },
          ],
        ),
    ].where((section) => section.$3.isNotEmpty).toList();
    if (sections.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (synthetic) ...[
          const SizedBox(height: 16),
          Text('Synthetic fixture metadata', style: theme.textTheme.labelLarge),
        ],
        for (final (label, icon, values) in sections)
          _DetailSection(
            title: label,
            icon: icon,
            children: [
              for (final (index, value) in values.indexed)
                Padding(
                  padding: EdgeInsets.only(top: index == 0 ? 0 : 6),
                  child: Text(value),
                ),
            ],
          ),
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
