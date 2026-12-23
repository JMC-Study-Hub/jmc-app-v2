// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../courses_contract/course_responses.dart';

enum CurriculumLessonMedia { reading, video, readingAndVideo }

class CurriculumLessonCard extends StatelessWidget {
  const CurriculumLessonCard({
    super.key,
    required this.lesson,
    required this.number,
    required this.locked,
    required this.available,
    this.media,
    this.onTap,
  });

  final CurriculumItem lesson;
  final int number;
  final bool locked;
  final bool available;
  final CurriculumLessonMedia? media;
  final VoidCallback? onTap;

  static const _lockedSurface = Color(0xFFE8EDF2);
  static const _lockedIcon = Color(0xFFDAE2E8);
  static final _numberedTitle = RegExp(
    r'^(?:(?:lesson|lecture|chapter|पाठ|अध्याय)\s*#?\s*[0-9०-९]+'
    r'(?:$|[\s:.)\-–—])|[0-9०-९]+[:.)\-–—]\s+)',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final success = dark ? colors.onTertiaryContainer : JmcColors.success;
    final action = locked || !available || !lesson.accessible ? null : onTap;
    final completed = !locked && lesson.completed == true;
    final (icon, iconBackground, iconColor) = switch ((
      locked,
      completed,
      media,
    )) {
      (true, _, _) => (
        Icons.lock_outline,
        dark ? colors.surfaceContainerHighest : _lockedIcon,
        colors.onSurfaceVariant,
      ),
      (_, true, _) => (
        Icons.check_circle_outline,
        dark ? colors.tertiaryContainer : JmcColors.successSurface,
        success,
      ),
      (_, _, CurriculumLessonMedia.video) => (
        Icons.play_circle_fill,
        JmcColors.navy,
        JmcColors.white,
      ),
      (
        _,
        _,
        CurriculumLessonMedia.reading || CurriculumLessonMedia.readingAndVideo,
      ) =>
        (Icons.menu_book_outlined, JmcColors.paleLemon, JmcColors.navy),
      _ => (Icons.description_outlined, JmcColors.paleLemon, JmcColors.navy),
    };
    final mediaLabel = switch (media) {
      CurriculumLessonMedia.reading => 'Reading lesson',
      CurriculumLessonMedia.video => 'Video lesson',
      CurriculumLessonMedia.readingAndVideo => 'Reading and video',
      null => null,
    };
    final availability = completed
        ? 'Completed'
        : available
        ? 'Available'
        : 'Unavailable';
    final status = locked
        ? (lesson.unlockMessage ?? 'Locked')
        : [availability, if (mediaLabel != null) mediaLabel].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: locked
          ? (dark ? colors.surfaceContainerHigh : _lockedSurface)
          : colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action,
        mouseCursor: action == null ? SystemMouseCursors.basic : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBackground,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: iconColor,
                  size: 21,
                  semanticLabel: locked ? 'Locked' : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_numberedTitle.hasMatch(lesson.title.trimLeft())) ...[
                      Text(
                        'Lesson ${number.toString().padLeft(2, '0')}',
                        style: text.labelLarge?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      lesson.title,
                      style: text.bodyLarge?.copyWith(
                        color: locked
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      status,
                      style: text.bodySmall?.copyWith(
                        color: locked || availability == 'Unavailable'
                            ? colors.onSurfaceVariant
                            : success,
                      ),
                    ),
                  ],
                ),
              ),
              if (action != null) ...[
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, color: colors.onSurface, size: 20),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
