# Flutter Build 18 cumulative engineering

Candidate version `0.1.17 (18)`. The source baseline is HEAD `28b9987` plus the existing dirty Build 17 worktree. The local checkout had no matching release tag or APK in the inspected build and deliverables locations. Distribution records and the stakeholder device version are separate checks before release.

## Mock Test PRO

The stakeholder script enables the authenticated MTP integration for the canonical HTTPS production origin. Discovery, start/resume and attempt capabilities come from the server. The production pilot pair and negative control remain backend policy. The app contains no pilot IDs or answers. The LocalWP and production APKs use different Android package IDs and Keystore aliases. Production uses the common account transport without laboratory headers.

Question edits and navigation update the local presentation. Restart recovery distinguishes unassigned drafts from one immutable operation with exact bytes. A 450 ms quiet period absorbs normal interaction bursts. A 2 s maximum under continuous edits starts synchronization when the previous operation and the local write are settled. Saves carry at most three items. Visit changes can ride on a save or flush before transition. There is one synchronization owner per actor and examination. The backend's current section and sequence remain authoritative. In-flight GETs coalesce by route and account. Debug counters count transport calls and mask route IDs.

The existing operations and result-release rules cover all six question types. Transitions and final submission wait for the confirmed sequence. A failed acknowledgement retains its exact journal. Launch and lifecycle recovery inspect authoritative state first. Any explicit save replay requires a compatible server state and the original bytes. Resume and submission respect native expiry.

| Matched fixture sequence | Build 17 dispatch pattern | Build 18 |
| --- | ---: | ---: |
| Three Multiple Select changes and one question navigation | 4 save POSTs + 4 state GETs | 1 save POST + 1 state GET |
| Timer rendering before expiry | 0 | 0 |

With an unchanged answer and another question navigation after synchronization, the Build 18 request count stayed at two. The delayed-acknowledgement fixture kept the first request byte-identical, flushed the newer draft as sequence two and dispatched one transition. These measurements describe the deterministic Flutter fixture.

## Completion, learning and appearance

Legacy completion reads supply display data only. Enhanced reads require `lessons`, `next_item_id` and `reconciliation_required`. Lesson and formal course writes require their own positive eligibility and recheck before dispatch. Empty completion POSTs use `data.already_completed` and `data.state` to verify native state. A recovery hold disables writes. Following an uncertain write, refresh uses GET and only positive completion confirms the outcome. An incomplete reread retains the client hold for the repository lifetime. Formal completion stays distinct from 100% learning progress and Continue Learning uses the verified next item when available. Production completion remains held.

Course Details reserves loading space before showing its actions. Optional details collapse when absent. The two enrolled action rows use full-width controls with 10 dp separation. My Learning retains verified cards during refresh and uses an initial animated placeholder with reduced-motion support. Recoverable video errors offer retry without dropping the reader. Native Vimeo controls, the required WebView playback gesture, and fullscreen/orientation handling remain in place. The server-protected player still requires its own supported play gesture on configurations that cannot carry the initial tap across asynchronous authorization.

Account settings apply Light, Dark or System immediately using shared theme tokens. Android persists the preference within each installed app. Package installation timestamps preserve Light when a prior installation can be identified, and new installations use System. The app and its route/controller instances stay mounted during theme changes. Native video and images retain their original colors.

## Manual stakeholder release

Run in Windows PowerShell. Confirm 0.1.17 (18) is unused in stakeholder distribution records and that the target device is running the expected application. Use the same approved signing keystore as Build 17. The script prompts for its password privately and verifies signing identity, package, version and APK alignment before publishing the local output.

```powershell
Set-Location 'D:\Development\Projects\jmc-app-v2'
git tag --list '*0.1.17*'
adb devices -l
$stakeholderDevice = '<device serial>'
adb -s $stakeholderDevice shell dumpsys package com.jmcstudyhub.jmc_app_v2.authenticated | Select-String 'versionCode=|versionName='
& .\scripts\build_stakeholder_release_v18.ps1
adb -s $stakeholderDevice install -r '.\build\stakeholder-0.1.17\jmc-stakeholder-0.1.17-18-signed.apk'
```

Production device acceptance is pending. Use the authorized pilot account and assigned exam only after the release owner approves a physical write. Verify the negative control is denied with read-only checks. Verify the production completion action stays unavailable.

## Read-only LocalWP attempt 34 diagnostic

The accepted APK's debug UID can list the actual encrypted slot and its possible AtomicFile companions. Use Windows PowerShell and the existing app installed on the device. An accessible directory with all three names absent establishes that there is no stored journal for this actor/test on that installation. Access errors are inconclusive. The presence of any file is inconclusive because a journal can have no pending operations and the Keystore key is app-private.

```powershell
adb devices -l
$mtpDevice = '<LocalWP device serial>'
adb -s $mtpDevice shell run-as com.jmcstudyhub.jmc_app_v2.local ls -ld no_backup
adb -s $mtpDevice shell run-as com.jmcstudyhub.jmc_app_v2.local ls -l no_backup/jmc.mtp.v1.controlledLocal.jmc-dev.local.8990.12 no_backup/jmc.mtp.v1.controlledLocal.jmc-dev.local.8990.12.bak no_backup/jmc.mtp.v1.controlledLocal.jmc-dev.local.8990.12.new
```

If the slot exists, the Build 18 LocalWP debug application offers **Mock Test PRO → Test 12 → Inspect local recovery** for the authenticated owner. Inspect the status for attempt 34 or note that the slot contains no journal. The diagnostic opens the encrypted file without AtomicFile recovery, treats incomplete atomic writes as inconclusive and exposes only the attempt and operation status. It never calls an examination mutation or removes a journal. Using this option on the accepted installation requires a separately approved same-signature app update. Preserve the installed APK, storage and fixture until that decision is made. No physical verification was performed during engineering.

## Verification and change inventory

| Check | Result |
| --- | --- |
| Focused Flutter suite for MTP, completion, enrolled learning, remote preview, appearance and Course Details | 105 passed, 1 failed. The failure reproduced on the original Build 17 checkout snapshot. |
| `flutter --no-version-check test --no-pub --reporter expanded --timeout 35s` | 715 passed, 18 failed. All 18 failed with the same assertions when replayed against untouched Build 17 source. |
| `dart --suppress-analytics analyze` | Zero errors. Two warnings in unchanged LocalWP readiness code and four deprecation notices in unchanged files. |
| PowerShell parser for the stakeholder release script | Passed. Release build and signing are pending. |

The baseline failures are in `catalogue_widget_test.dart` (3), `connected_learner_test.dart` (3), `controlled_catalogue_test.dart` (1), `course_contract_presentation_test.dart` (2), `course_details_access_test.dart` (1), `curriculum_lesson_card_test.dart` (1), `dynamic_catalogue_test.dart` (1), `local_native_learning_test.dart` (1), `local_public_catalogue_paging_test.dart` (1), `navigation_shell_test.dart` (2), `student_resources_test.dart` (1) and `ui_refinement_test.dart` (1). The regression run remains red. Native Android Keystore, appearance migration and production playback require device qualification. No APK, physical attempt, backend mutation or production request was executed during engineering.

Historical LocalWP acceptance remains the separate 22 automated, 9 read-only, 12 writable and 10 native synchronization results. Attempt 34 scored 9.50/12 with 5 correct, 1 incorrect and 25 contiguous saves. Those figures describe the previous physical build.

- MTP and storage touch `main_authenticated.dart`, the MTP repository, examination controller, draft storage and pages, and Android `SecureSessionStore.kt`.
- Completion and access touch the Courses response and adapter, session and learning repositories, remote preview backend and `LocalLearningController`.
- Learning presentation touches Catalogue and Course Details, My Learning, enrolled course actions and curriculum, lesson reading and video recovery.
- Appearance touches the app root, theme and recovery widgets, Account settings, login and Google dialogs, Home, learner views and native quiz presentation.
- Regression coverage lives in the three `build18_*_test.dart` files and the updated MTP, local native learning and remote preview fixture suites. `scripts/build_stakeholder_release_v18.ps1` carries the release configuration.
