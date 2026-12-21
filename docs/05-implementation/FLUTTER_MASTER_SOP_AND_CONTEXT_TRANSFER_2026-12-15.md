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

Android launcher identity is selected automatically by the existing Flutter entry point. The authenticated production build uses the JMC Study Hub name, the official wordmark on navy and the existing authenticated package and release signing identity. The controlled `lib/main_local_courses.dart` debug build uses JMC LocalWP, a yellow JMC icon marked LOCAL, and a LOCALWP strip throughout its UI. Its existing local package and secure session environment are preserved. Both identities have adaptive icon resources and legacy density-specific icons. The next scheduled builds will include these resources.

Use [Flutter production stabilization, 20 December 2026](FLUTTER_PRODUCTION_STABILIZATION_2026-12-20.md) for the current Build 12 baseline, release verification and Academic handoff.

- Coordinate the next read-only quiz acceptance with Backend Engineering. Document contracts for attempt creation, server timing, autosave or answer submission, results and retry rules before adding native writes.
- Schedule a controlled standalone video contract check when production pilot approval is available. Verify server eligibility and grant denial for unapproved sessions during that window.
- Carry the guest panel and header profile menu into the next scheduled stakeholder build. No new APK was prepared for this backup.

## Build 14 preparation

Build 14 (0.1.13) extends the production pilot lesson policy for RC2.3.1. Student 8993 retains 178432-178434 and adds 187997-188000 in course 178430. Student 8994 retains 173375-173377 and adds 188021-188024 in course 173275. The manual release script is `scripts/build_stakeholder_release_v14.ps1`.

Build 14 opened the eight onboarding lessons but its native Vimeo policy still contained six academic lesson IDs. The audit recorded the resulting absent onboarding grant and player requests. That audit and the backend handoff are the historical baseline.

<a id="build-15-preparation-21-december-2026"></a>

## Build 15 implementation and acceptance, 21 December 2026

Version 0.1.14 (15) was accepted against production RC2.3.1. Backend Engineering explicitly authorized removal of redundant client academic ID restrictions and confirmed independent server enforcement of rollout, identity, enrollment, entitlement, protected content and video grants. [Architecture audit](../02-architecture/PRODUCTION_ARCHITECTURE_AND_DYNAMIC_DATA_AUDIT_2026-12-21.md)

- The Flutter academic path derives course eligibility from authenticated My Learning and lesson membership from the current course-bound curriculum. It consumes `access`, `mobile_available`, `lock_reason`, `next_item_id`, read-only quiz membership, configured bootstrap capabilities and `video_playback.can_play`. RC2.3.1 Stage A uses authenticated resource responses where no learning capability flag name is configured. Typed protected reads validate the course context at dispatch and response. Backend denial remains authoritative.
- The Android bridge validates canonical HTTPS player routes with positive lesson IDs of up to ten digits. Preparation remains inert. A current, correctly formatted grant authorizes one POST to its exact page with no bearer or cookie headers. Flutter continues to verify the returned player URL, expiry and current session. The local debug fixture retains its existing route and the release retains the trusted origin and standalone-video identity.
- Curriculum commits and clears require the initiating account/session generation, authorization revision and latest request generation. Invalidation advances the request generation. A refreshed session must re-establish its listing and curriculum under its current authorization. Deferred HTTP 200 and 403 fixture responses from the previous revision were exercised after a newer successful snapshot, including a valid video grant from the retained snapshot.
- The six academic and eight onboarding lessons are regression inputs. Newly authorized IDs have no corresponding production source mapping. The remaining preview usernames and LocalWP IDs serve the legacy nonproduction login and local fixture paths. The production release continues to disable academic completion, quiz attempts/submission, Mock Test PRO and commerce, and keeps the accepted accounts, application identity and player lifecycle contracts.

### Focused validation

| Check | Result |
| --- | --- |
| Remote learning, Stage A read and LocalWP transport, Android identity, video grant and playback fixtures | 81 passed |
| Production Google, persistent sessions, account management and lifecycle fixtures | 47 passed |
| Final rerun of the modified remote learning suite, including current curriculum denial and release-equivalent Stage A flags | 50 passed (included in the 81 above) |
| Kotlin 2.4.20 compilation of the actual Android bridge, session store and Vimeo policies against the installed Android SDK and Flutter embedding | Passed. Existing deprecated WebView callback warning and compiler JDK warning. |
| JVM execution of the production `VimeoRedemption` policy | All three test groups passed. Includes all 14 existing lesson routes, three dynamic numeric routes, exact origin/path, LocalWP debug gate, inert preparation, invalid/expired grants, single-use POST, closure and fresh renderer redemption. |
| Targeted Dart analysis | No issues found. |
| PowerShell syntax and Git diff whitespace checks, including new files | Passed. |

The Flutter tests include renderer exit and position restoration, foreground/background transitions, account switches, denied access, locked and mobile-unavailable items, course-bound reads, protected rich images, owned quiz history, dynamic resume and read-only restrictions. Test responses are synthetic fixture evidence.

Physical production acceptance on the POCO M7 Pro 5G finished with **34 passed, zero failed and one N/A**, with no reported defects. Video playback passed 14/14, video functionality 6/6, academic functionality 6/7 and authentication and security 8/8. Existing quiz history was not applicable. The signed APK at `build/stakeholder-0.1.14/jmc-stakeholder-0.1.14-15-signed.apk` was verified at SHA-256 `2C02952F80E6EE04826E90E30A036F4B4C5270B2C0D5B1DEF80F9B2342F1BFB1`. The pre-commit HEAD was `0ec87e763d68889d2638899544964298d2f43fa0`. The existing controlled scope is accepted. Broader rollout and Academic writes remain pending. [Production acceptance record](FLUTTER_BUILD_15_PRODUCTION_ACCEPTANCE_2026-12-21.md)

### Build 15 implementation files

| File | Change |
| --- | --- |
| `lib/features/remote_demo/remote_demo_backend.dart` | Dynamic academic authorization, capability checks, curriculum snapshot generation guard |
| `lib/features/courses_repository/session_courses_repository.dart` | Course-bound protected request validation |
| `android/app/src/main/kotlin/com/jmcstudyhub/jmc_app_v2/SecureVimeoView.kt` | Dynamic native player authorization and grant dispatch |
| `android/app/src/main/kotlin/com/jmcstudyhub/jmc_app_v2/VimeoRedemption.kt` | Canonical route and one-use native grant policy |
| `test/remote_user_preview_test.dart` | Dynamic course/lesson, denial, isolation and stale-response regressions |
| `test/native_android/VimeoRedemptionTest.kt` | Real Kotlin authorization regression |
| `scripts/test_native_vimeo_authorization.ps1` | Offline Kotlin compilation and JVM test runner |
| `scripts/build_stakeholder_release_v15.ps1` | Build 15 release preparation with Build 14 signing and OAuth configuration |
| Flutter continuity and dedicated production acceptance record | Implementation, validation and manual release instructions |

The cumulative source preservation also includes the shared Flutter application shell, authenticated and LocalWP entry points, LocalWP Stage A integration and runner, Android environment identities and launcher assets, and their regression tests. Builds 13 and 14 release scripts preserve the preceding release configurations.

### Manual release and installation

Use a private PowerShell console in the existing workspace. The release script preserves the established certificate, OAuth client ID, authenticated application ID, Stage A Read, rich reading and standalone video definitions. It produces and verifies the signed APK before publishing it to the destination. The keystore path comes from the existing local signing record or the configured `JMC_DEMO_KEYSTORE`. Enter the password only at the hidden prompt.

```powershell
Set-Location 'D:\Development\Projects\jmc-app-v2'
$env:JAVA_HOME = 'D:\Android Studio\jbr'
$env:ANDROID_HOME = 'C:\Users\intel\Android'
$env:GRADLE_USER_HOME = 'D:\Development\Caches\Gradle'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_stakeholder_release_v15.ps1
Get-Content .\build\stakeholder-0.1.14\status.json
Get-Content .\build\stakeholder-0.1.14\SIGNED.sha256
```

After the status reports `complete`, connect the designated device and install the verified update.

```powershell
$adb = Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'
& $adb devices -l
& $adb install -r '.\build\stakeholder-0.1.14\jmc-stakeholder-0.1.14-15-signed.apk'
& $adb shell dumpsys package com.jmcstudyhub.jmc_app_v2.authenticated | Select-String 'versionCode=|versionName='
& $adb shell am start -n com.jmcstudyhub.jmc_app_v2.authenticated/com.jmcstudyhub.jmc_app_v2.MainActivity
```

Expected APK `build\stakeholder-0.1.14\jmc-stakeholder-0.1.14-15-signed.apk`, versionName `0.1.14`, versionCode `15`.

To repeat the offline native regression using the same configured toolchain, run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\test_native_vimeo_authorization.ps1`. It compiles test classes under `build/native-vimeo-tests` and runs the actual Kotlin redemption policy on the JVM.
