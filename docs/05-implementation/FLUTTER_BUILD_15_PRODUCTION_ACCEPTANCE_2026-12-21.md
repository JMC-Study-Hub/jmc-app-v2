# Build 15 production acceptance

Physical production acceptance passed on 21 December 2026 on a POCO M7 Pro 5G. No defects were reported.

| Release evidence | Value |
| --- | --- |
| Version and build | 0.1.14 (15) |
| Android package | `com.jmcstudyhub.jmc_app_v2.authenticated` |
| Production backend | RC2.3.1 |
| APK | `build/stakeholder-0.1.14/jmc-stakeholder-0.1.14-15-signed.apk` |
| SHA-256 | `2C02952F80E6EE04826E90E30A036F4B4C5270B2C0D5B1DEF80F9B2342F1BFB1` |
| Pre-commit HEAD | `0ec87e763d68889d2638899544964298d2f43fa0` |

The locally computed APK SHA-256 matched the reported checksum and the release script's completed status record.

| Physical acceptance | Passed | Failed | N/A |
| --- | ---: | ---: | ---: |
| Video playback | 14 | 0 | 0 |
| Video functionality | 6 | 0 | 0 |
| Academic functionality | 6 | 0 | 1 |
| Authentication and security | 8 | 0 | 0 |
| **Overall** | **34** | **0** | **1** |

Existing quiz history was not applicable. Prior validation recorded 128 passing focused Flutter tests, passing native Kotlin authorization tests and clean targeted Dart analysis.

Acceptance covers the existing controlled production scope. Broader dynamic backend rollout and Academic write functionality remain pending milestones. The release uses authenticated enrollment, curriculum and video eligibility responses, canonical native player routes and revision-guarded curriculum snapshots. [Flutter implementation and release procedure](FLUTTER_MASTER_SOP_AND_CONTEXT_TRANSFER_2026-12-15.md#build-15-implementation-and-acceptance-21-december-2026)
