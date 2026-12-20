// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'consumption_only.dart';
import 'course.dart';
import 'course_thumbnail.dart';

class CourseDiscoveryTile extends StatelessWidget {
  const CourseDiscoveryTile({
    super.key,
    required this.course,
    required this.onTap,
    required this.showWebsiteInformation,
    this.vertical = false,
    this.onTaxonomy,
  });

  final Course course;
  final VoidCallback onTap;
  final bool showWebsiteInformation;
  final bool vertical;
  final ValueChanged<CourseTaxonomyFilter>? onTaxonomy;

  @override
  Widget build(BuildContext context) {
    if (vertical) {
      final theme = Theme.of(context);
      return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CourseFeaturedImage(
                course: course,
                fit: BoxFit.cover,
                rounded: false,
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(course.title, style: theme.textTheme.titleMedium),
                    if (course.categories.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      if (onTaxonomy case final apply?)
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final term in taxonomyChoices(
                              course.categories,
                              isTag: false,
                            ))
                              ActionChip(
                                label: Text(term.name),
                                onPressed: () => apply(term),
                              ),
                          ],
                        )
                      else
                        Text(
                          course.categories
                              .map((term) => term.name)
                              .join(' · '),
                        ),
                    ],
                    if (course.rating case final rating?)
                      Text(courseRatingLabel(rating)),
                    if (showWebsiteInformation)
                      const Text(websitePurchaseInformation),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'View course',
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final metadata = [
      if (course.categories.isNotEmpty)
        Text(course.categories.map((term) => term.name).join(', ')),
      if (course.tags.isNotEmpty)
        Text(
          course.tags.map((term) => term.name).join(', '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      if (course.rating case final rating?) Text(courseRatingLabel(rating)),
    ];
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            onTap: onTap,
            leading: SizedBox(
              width: 56,
              height: 48,
              child: CourseThumbnail(
                course: course,
                placeholder: const Center(
                  child: Icon(Icons.image_not_supported_outlined),
                ),
              ),
            ),
            title: Text(course.title),
            subtitle: metadata.isEmpty
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: metadata,
                  ),
          ),
          if (showWebsiteInformation)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(websitePurchaseInformation),
            ),
        ],
      ),
    );
  }
}

String courseRatingLabel(({num average, int count}) rating) =>
    '${rating.average} / 5 (${rating.count} ${rating.count == 1 ? "rating" : "ratings"})';
