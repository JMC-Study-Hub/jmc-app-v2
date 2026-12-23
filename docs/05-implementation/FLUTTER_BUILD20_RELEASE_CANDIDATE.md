# Flutter Build 20 release candidate

Version `0.1.19` (20), application ID `com.jmcstudyhub.jmc_app_v2.authenticated`, branch `build20-general-academic`. The source baseline is `6997d191c2def0384a077885a10d5143773b56b2`, the commit resolved by local `main` and `flutter-v0.1.18-build19`. The existing signed Build 19 APK is 59,910,724 bytes and matches SHA-256 `F1E4AF6ABBB40E553123044E829B3F75D62F41AA0FB5BC7C1041AB554CD3B0E5`. Build 20 uses the same certificate fingerprint `63fe3a5271c237f48b8557b2ed7b0fa9a1d69c6beadeb06205ac0b15d1c3803e`. See `FLUTTER_BUILD20_RELEASE_CANDIDATE.json` for the exact source inventory and hashes.

## Executable contract reconciliation

Used `D:\Development\Sandbox\jmc-build20-handoff\backend-source` read-only. The handoff records transfer SHA-256 `f011b2eefb669951d04aab38fd5a4f5a6184ab383e0cccaa5766b81eb457a437` and accepted release archive SHA-256 `c4eb0369c9874e2489d33fac11bea43f78e7d31b1ac9dde9adb04df7fb8fb38c`. Sixteen relevant files matched the supplied SHA-256 list and every applicable source-delta entry. This is archive-derived evidence. No authenticated HTTPS captures were supplied or collected.

| Reference path relative to `backend-source` | SHA-256 |
| --- | --- |
| `source/jmc-mobile-courses/jmc-mobile-courses.php` | `8cd5a387977d94c2d8a6c6f8c267a183f867cc6b19d674f99c83be63e6e6219d` |
| `source/jmc-mobile-courses/completion-integration.php` | `8ed99e8fbdcbc46f30c676876fae5b7f642084868a0e5591ff6052e1e4382e0c` |
| `source/jmc-mobile-courses/completion-coordinator.php` | `450450375c56a9410a4027dd014280eec68379e5500ffe37af8303debbb06e66` |
| `source/jmc-mobile-courses/completion-progress-policy.php` | `7d40f8e5460b24bdd9ee23558761cb33fbb0de226ce50190c8f73f04b76f4c0e` |
| `source/jmc-mobile-courses/production-full-curriculum.php` | `d537cab3fc13a3025775affdab36d28c78d5988a96b75ee6127bcab7dc1ba542` |
| `source/jmc-mobile-courses/academic-read.php` | `e74372353b3f5eecf5ef7f2d16dbad915ac8f96bbd1adc21e8d4e093e3cb81dd` |
| `source/jmc-mobile-accounts/production-academic-read-session.php` | `5e7c28b620dee7a013d877c3dc0abaa43fa25603d9c2c97447ce570132b45b9f` |
| `source/jmc-mobile-courses/native-entitlement.php` | `b0e88c3a0a97a3e257dd33daa4a06f226c036e29ba053a12cb10a9b1a41e903b` |
| `source/jmc-mobile-courses/video-routes.php` | `3ef2d59cd750923478e8dfd0d6b9b3fd7e5bdb94d57c81580ada3393a5c6b1ce` |
| `fixtures/general-test.php` | `ea8057bf1246b1a9b7f9ef88ab990bca33a0d098dbdc191321a5859869c0e146` |

- General learning uses the existing authenticated listing, full curriculum, protected reading and Vimeo grant routes on the exact production origin. Enrollment, account identity, resource access, drip and media decisions remain server-authoritative. Authorization recovery revalidates the retained course's listing page. The release define enables general completion only on the designated production Stage A transport. The native quiz and MTP client admission paths and release settings retain their existing scope.
- `GET /courses/{id}/completion` returns `course_id`, `completed`, `can_complete`, `progress`, nullable `next_item_id`, `lessons` (`lesson_id`, `completed`, `can_complete`) and `reconciliation_required`. Legacy read states do not authorize writes. False eligibility and unknown state keep actions unavailable. Each write requires a fresh positive response for its specific target and a single-use authorization tied to the current account context.
- `POST /lessons/{id}/complete` and `POST /courses/{id}/complete` use the registered paths and a bearer with a zero-byte body. The client sends no student identifier, query, cookie, nonce, reading header or method override. The private no-store response envelope supplies `success`, `data` or `error` and `meta.request_id`. The mutation data contains `already_completed` and structured `state` with `course_id`, ordered `items`, `progress`, nullable `next_item_id`, integer `formal_id` and boolean `can_complete`. The client verifies the target record and applies only the returned state. The formal action requires gated GET eligibility even when progress reaches 100%.
- The client serializes writes for the actor and retains an uncertain course-level barrier for timeouts, malformed acknowledgements, ambiguous conflicts and all 503 responses. A clean GET that confirms the exact native operation clears that barrier. An incomplete GET cannot prove rollback. An unresolved barrier is retained for the live repository across navigation and same-actor reauthentication. After process restart the app depends on verified server state and its durable recovery barrier. No client job invokes operational recovery or notification replay.
- `CONTENT_LOCKED_OR_UNSUPPORTED`, `VIDEO_OR_NATIVE_VALIDATION_DENIED`, `COMPLETION_NOT_ALLOWED`, session expiry and owner-access loss use distinct paths. Read and video credentials are invalidated on access loss. Returned state updates the shared course cache used by the active reader, curriculum, My Learning and Continue Learning. A stale read cannot replace a newer completion result. The successful write leaves lesson text, scroll view and the Vimeo widget mounted. Fresh server validation still runs when a lesson is opened from a course card.

| Verified error envelope status | Wire codes |
| --- | --- |
| 400 | `INVALID_REQUEST` |
| 401 | `AUTH_REQUIRED`, `SESSION_REVOKED`, `TOKEN_EXPIRED` |
| 403 | `ACCESS_DENIED`, `CONTENT_LOCKED_OR_UNSUPPORTED`, `VIDEO_OR_NATIVE_VALIDATION_DENIED`, `NATIVE_ENROLLMENT_CONTEXT_UNVERIFIED`, `INVALID_NONCE` |
| 404 | `RESOURCE_NOT_FOUND` |
| 409 | `ALREADY_COMPLETED`, `COMPLETION_BUSY`, `COMPLETION_NOT_ALLOWED` |
| 503 | `COMMIT_UNKNOWN`, `QUIZ_RECONCILIATION_REQUIRED`, `COMPLETION_RECONCILIATION_REQUIRED`, `COMMITTED_EFFECT_REQUIRES_RECONCILIATION`, `COMMITTED_STATE_REQUIRES_RECONCILIATION`, `DEPENDENCY_UNAVAILABLE` |

## Qualification

| Command | Result |
| --- | --- |
| `flutter --no-version-check test --no-pub test/remote_user_preview_test.dart --plain-name 'Build 20 general academic' --reporter expanded --timeout 25s` | 8 passed, exit 0. Local loopback wire test, mocked production handler responses and Flutter widget test. |
| `flutter --no-version-check test --no-pub --reporter expanded --timeout 35s` | 727 passed, 18 failed, exit 1, one cumulative run. Frozen Build 19 records 719 passed and 18 failed. |
| `dart --suppress-analytics analyze --no-fatal-warnings lib test` | Exit 0, zero errors, two warnings and four deprecation notices in unchanged files. |
| PowerShell parser on `scripts/build_stakeholder_release_v20.ps1` | Exit 0, no parser errors. Build and signing are operator-owned. |

The eight new tests account for the additional passes. The 18 failures match the file distribution in the retained Build 18 report. Build 19's handoff did not record exact failing test identities, so identity-level inheritance from Build 19 remains unverified. The cumulative suite remains red. No additional physical Native Quiz or MTP attempts were performed.

| ID | Automated result | Build 20 physical result |
| --- | --- | --- |
| B20-01 | PASS. Ordinary fixture identity receives listed-course access through the full curriculum and lesson routes. | NOT EXECUTED. Verify an ordinary eligible enrolled account over production HTTPS. |
| B20-02 | PASS. An unlisted course yields no protected repository. Revoked access clears the shared snapshot. | NOT EXECUTED. Negative scenario covered in fixtures. |
| B20-03 | PASS. An eligible incomplete lesson renders the completion action. | NOT EXECUTED. |
| B20-04 | PASS. Exact empty HTTP request and native acknowledgement shape with a synthetic handler. | NOT EXECUTED. Requires an authorized authenticated production completion. |
| B20-05 | PASS. Delayed acknowledgement and duplicate tap produce one mutation. Already-completed native replies are applied silently. | NOT EXECUTED. |
| B20-06 | PASS. Reopening reads the completed state and omits the action. | NOT EXECUTED. |
| B20-07 | PASS. A completion updates shared native progress and next item without another curriculum or lesson fetch. | NOT EXECUTED. |
| B20-08 | NOT EXECUTED. Flutter fixtures do not exercise the website. | NOT EXECUTED. Compare native website and app state after an authorized operation. |
| B20-09 | PASS. A locked item and absent eligibility prevent dispatch. | NOT EXECUTED. Negative scenario covered in fixtures. |
| B20-10 | PASS. 100% without positive formal eligibility does not expose the action. | NOT EXECUTED. |
| B20-11 | PASS. A native formal record confirms completion, suppresses duplicates and survives a lost acknowledgement via GET. | NOT EXECUTED. Requires a naturally eligible course. |
| B20-12 | PASS. 503, an incomplete reread, held recovery, late responses and account switching preserve the barrier and prevent replay across sessions. | NOT EXECUTED. Fault scenarios were confined to fixtures. |
| B20-13 | PASS. The Flutter Vimeo widget and study material stay mounted across completion. | NOT EXECUTED. Active native playback during a production completion remains to be checked. |
| B20-14 | PASS. General learning never grants quiz admission by itself. The Build 19 MTP implementation and pilot settings are unchanged. | NOT EXECUTED. The previous 11/11 Build 19 physical MTP results remain the operator's separate evidence. |

## Operator commands

The local checkout has no `0.1.19` tag or stakeholder output directory. On the authorized private workstation, confirm the version is unused in stakeholder distribution records. Set `JAVA_HOME` and `ANDROID_HOME` or `ANDROID_SDK_ROOT` to the existing approved toolchain locations. Use the same approved keystore as Build 19. The script uses the established signing workflow, prompts privately, verifies the certificate, package and release version, and refuses to reuse an existing `build/stakeholder-0.1.19` directory.

```powershell
Set-Location 'D:\Development\Projects\jmc-app-v2'
git branch --show-current
git rev-parse 'flutter-v0.1.18-build19^{commit}'
git tag --list '*0.1.19*'
Get-FileHash -Algorithm SHA256 '.\build\stakeholder-0.1.18\jmc-stakeholder-0.1.18-19-signed.apk'
& .\scripts\build_stakeholder_release_v20.ps1
Get-Content '.\build\stakeholder-0.1.19\status.json'
Get-FileHash -Algorithm SHA256 '.\build\stakeholder-0.1.19\jmc-stakeholder-0.1.19-20-signed.apk'
adb devices -l
$stakeholderDevice = '<serial from adb devices -l>'
adb -s $stakeholderDevice shell dumpsys package com.jmcstudyhub.jmc_app_v2.authenticated | Select-String 'versionCode=|versionName='
adb -s $stakeholderDevice install -r '.\build\stakeholder-0.1.19\jmc-stakeholder-0.1.19-20-signed.apk'
adb -s $stakeholderDevice shell dumpsys package com.jmcstudyhub.jmc_app_v2.authenticated | Select-String 'versionCode=|versionName='
```

Use an ordinary eligible enrolled account for the non-pilot reading check. Use an approved naturally eligible lesson for an authenticated native completion and compare website state. Use a naturally eligible course for formal completion, or record it as unexecuted. Preserve the prior examination results and do not start a production examination for Build 20. No signed or unsigned Build 20 APK, production mutation, source commit, tag or push was produced in this session.
