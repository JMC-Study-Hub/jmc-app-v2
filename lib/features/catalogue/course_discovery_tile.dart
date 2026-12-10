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
  });

  final Course course;
  final VoidCallback onTap;
  final bool showWebsiteInformation;

  @override
  Widget build(BuildContext context) {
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
