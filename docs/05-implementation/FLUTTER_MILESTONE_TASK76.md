# Flutter milestone · Tasks 68–76

Closed on 10 December 2026.

## Delivered

- Unified guest browsing and sign-in. Home, My Learning, Account and Course Details reuse the Accounts bootstrap, identity, session refresh, logout and account isolation. The public catalogue, descriptions and thumbnails remain available to guests, with an archived catalogue fallback.
- Controlled-local My Learning uses the enrolled courses returned by LocalWP. Protected curriculum, sanitized reading lessons, Continue Learning and progress use server data. Lesson completion preserves reading content if the write or refresh is uncertain and provides a read-only status check.
- Formal course completion is available in curriculum and Learning Progress when the server grants eligibility. The bearer-authenticated action submits an empty body and refreshes authoritative status. A lesson progress value of 100% is independent of formal course completion.
- SCR-16 has an isolated Android Vimeo WebView with an approved HTTPS embedding origin, restricted navigation, validated SDK events, fullscreen and session-bound disposal. Playback observations stay in memory. The player produces zero progress writes.

## Verification and acceptance

| Check | Result |
| --- | --- |
| Flutter analysis | Zero errors or warnings. Exit code 1 for two informational `deprecated_member_use` diagnostics on Material imports in `protected_vimeo_view.dart` and `video_lesson_preview_test.dart`. |
| Full automated regression suite | 389 passed. |
| Unified User Mode physical acceptance | 13/13 passed, carried forward. |
| Formal course completion physical acceptance | 6/6 passed, carried forward. |
| Accepted Connected Guest Mode APK | 51,487,702 bytes. SHA-256 `BD270161E1BC26CA6949ECE961A596D5C6BABB6E16A70106375FC57031CD8056` matches the accepted artifact. |

Task 75 named Accounts `0.5.0-local.10` and Courses `0.3.2-local.10`. The installed LocalWP plugin headers reported Accounts `0.5.0-local.11` and Courses `0.3.2-local.10`. The Task 75 read for student 8983 and course 26539 returned HTTP 200 with `can_complete: true` and `completed: false` before the reported physical completion checks.

## Pending dependencies and limits

- Protected Vimeo playback remains gated pending the accepted authenticated player contract and physical-device playback and fullscreen verification with its hosted page.
- Remote authenticated use requires an authorized HTTPS backend origin and verified capabilities. Sessions are currently in memory. Persistent sessions require a platform secure-storage implementation.
- Learning mutations remain restricted to approved LocalWP synthetic resources. Native free enrolment awaits separate clearance. Quizzes and Mock Test PRO remain deferred.
