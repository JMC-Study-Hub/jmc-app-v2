# JMC App V2 Flutter Master SOP and Context Transfer

15 December 2026 · Development milestone handoff

Repository [JMC-Study-Hub/jmc-app-v2](https://github.com/JMC-Study-Hub/jmc-app-v2), branch `main`. Coordinate any new official checkpoint number with 00 Master Chat.

## Implementation and acceptance

| Area | Current state and evidence |
| --- | --- |
| Video and unified lesson | Task 94 controlled physical playback passed 11/11, with 6/6 approved pilot videos playing across controlled runs. Task 97 places the existing isolated Android Vimeo player above Rich Reader on one scrolling screen. The player retains captions, CDN preflight handling, fullscreen and orientation restoration, bounded stalls and branded retry. |
| Server video eligibility | The lesson reading contract supplies `video_playback.can_play`. Playback requires strict `true`, current eligibility and a fresh server-authorized grant. Reading remains available when independently authorized. Session and entitlement changes clear protected state. The designated standalone release uses the server authorization path without debug ADB arming. |
| Native progress and formal completion | LocalWP physical acceptance passed 18/18. Tutor LMS supplies authoritative lesson status, percentage progress and formal course completion. Explicit capability and access checks gate controls. Successful completion refreshes curriculum, Content Drip and `next_item_id`. When the mutation response is ambiguous, including HTTP 302, the app makes one bounded read-only reconciliation and retains a manual status check if unresolved. Mutations are never replayed automatically. |
| Learning refresh | Account-scoped curriculum and My Learning state are reused during ordinary navigation, with deduplicated reads and access revalidation at relevant boundaries. Keep the curriculum structure, dynamic course progress and next available item tied to server responses. |
| UI | Restored splash and JMC branding, Home and Course Discovery, redesigned curriculum cards, and the eight consolidated refinements are present. These cover course details, catalogue/search, profile, live class availability, featured course imagery, My Learning, Account Settings and text-based article results. Archived course category and tag chips are below the featured image and access information, and the focused test scrolls to their actual contents. |
| Guest experience | Branded guest My Learning and the shared profile popup passed eight focused fixture tests covering tab headers, touch target, account routes, signup capability and removal of protected course content on sign-out. Signup is hidden in the current stakeholder configuration. |
| Native quiz | Read-only authorized overview with fixture practice for Single Choice, Multiple Choice, Matching and Ordering. Live attempts, submissions and grading await separate backend authorization and contracts. |

Physical totals are from the completed acceptance runs. The milestone backup uses focused verification and does not repeat those device checks.

## Production restrictions

- Keep production video disabled outside owner-approved pilot windows. A video-capable APK does not activate grants or grant eligibility. Keep the production lesson and formal course completion write flags disabled.
- Preserve existing profile, registration, password and session restrictions. Sign-out and revocation must clear protected state. Keep content, grants and tokens out of logs and screenshots.
- Use a fresh synthetic LocalWP fixture coordinated with Backend Engineering for any future mutation acceptance. Preserve the accepted progress and completion records, including students 8987 and 8989. The quiz milestone uses the approved LocalWP read-only fixture and requires no mutations.

## Signed APK inventory

The binaries are preserved under local `build/releases/` and backed up separately from Git.

| APK filename | SHA-256 |
| --- | --- |
| `jmc-connected-guest-mode.apk` | `bd270161e1bc26ca6949ece961a596d5c6babb6e16a70106375fc57031cd8056` |
| `jmc-enhanced-user-mode-preview-2026-12-12.apk` | `51fe9e55a0e6d9ca3d83a68d4c109f46c5d65f40058614fe23c88db1ef9415c3` |
| `jmc-user-mode-preview-production-2026-12-12.apk` | `c39b22e6047972d4398abefe489b6ec1798d96f1f0ef20eb1c12dd903f01b804` |
| `jmc-stakeholder-demonstration-2026-12-12.apk` | `0cbf35c525a41843d6f839bdc726e505b36c3df42efd8e78a35f0a979cf17203` |
| `jmc-stakeholder-demonstration-2026-12-14.apk` | `b7c103be70172677754cf7ae4f07e1d37dda05396b475021b4c3b6acec79bf16` |
| `jmc-stakeholder-video-capable-2026-12-15.apk` | `621e86f3d59b75884e80f711825e558e40cfbb750f3468bfa10ede22a4881cf4` |

## Working SOP

1. Confirm the repo, branch, intended task and current handoff. Keep production configuration and physical acceptance separate from fixture development.
2. Reuse the accepted auth, learning, Rich Reader and Vimeo components. Extend verified contracts with focused fixture tests for changed behavior, failure and authorization boundaries.
3. Record acceptance as local fixture, LocalWP physical or controlled production evidence. Preserve existing learner records and signed APKs. Obtain explicit approval for production pilot windows and mutation fixtures. The project owner grants standing authorization to sign JMC App V2 APKs using the approved signing configuration. Keyholders enter credentials in the private signing console. Public distribution requires separate authorization.
4. Keep build output, signing material, database dumps, diagnostic logs and sensitive screenshots in owner-controlled storage. Review individual staging paths and verify the remote branch before pushing.

## Production stakeholder acceptance, 19 December 2026

The cumulative 0.1.2 (3) build was signed and installed over the earlier stakeholder release on the designated POCO. Both approved pilots passed fresh conventional sign-in without a consent prompt, enrolled course access, protected lesson reading and Vimeo playback. The guest course-details rerun reached the details page and failed on an outdated image-placeholder assertion. All six archived APKs matched their hashes. [Acceptance evidence and signed artifact](../../build/stakeholder-auth-compat/ACCEPTANCE.md)

Guest Course Details is closed. The archived-course test now verifies the compact school-icon fallback inside `CourseFeaturedImage`. The category and tag assertions passed, targeted analysis reported no issues, and all seven signed APK hashes matched.

The 0.1.3 (4) cold-start investigation traced the stalled Android splash to Flutter’s first-frame deferral and the logo callback. The cumulative correction passed five force-stop launches, offline startup and recovery, and startup after reboot on the designated POCO. [Flutter cold-start defect record](FLUTTER_COLD_START_P0_2026-12-19.md)

## Immediate next work

Use [Flutter production stabilization, 20 December 2026](FLUTTER_PRODUCTION_STABILIZATION_2026-12-20.md) for the current Build 12 baseline, release verification and Academic handoff.

- Coordinate the next read-only quiz acceptance with Backend Engineering. Document contracts for attempt creation, server timing, autosave or answer submission, results and retry rules before adding native writes.
- Schedule a controlled standalone video contract check when production pilot approval is available. Verify server eligibility and grant denial for unapproved sessions during that window.
- Carry the guest panel and header profile menu into the next scheduled stakeholder build. No new APK was prepared for this backup.
