# Flutter Build 20 — Final Release Manifest

Date: 24 December 2026
Version: 0.1.19 (20)
Status: Accepted for controlled stakeholder demonstration

## Release identity

- Application ID: com.jmcstudyhub.jmc_app_v2.authenticated
- Branch: build20-general-academic
- Baseline: 6997d191c2def0384a077885a10d5143773b56b2
- APK: build/stakeholder-0.1.19/jmc-stakeholder-0.1.19-20-signed.apk
- APK size: 60009028 bytes
- APK SHA256: A7912128A8F5C8ED64C99B64ACE1E65AA0932A4524A3C33F7A0ACF234F5E3E3E
- Certificate SHA256: 63FE3A5271C237F48B8557B2ED7B0FA9A1D69C6BEADEB06205AC0B15D1C3803E
- APK signing schemes v2 and v3: PASS
- Build 19 certificate continuity: PASS

## Qualification

- Focused automated tests: 8/8 PASS
- Cumulative tests: 727 passed, 18 failed
- Exact Build 19 failure identity comparison: unavailable
- Scoped Dart analyzer errors: zero
- Candidate source fingerprints: 14/14 PASS
- Build 19 APK preservation: PASS
- Physical installation: PASS

## Physical acceptance

- General conventional student authentication: PASS
- General academic access: PASS
- B20-LEARN-01 entitlement correction: PASS and closed
- Paid and administrator-assigned course access: PASS
- Enrollment removal and reassignment: PASS
- Native lesson completion: PASS
- Curriculum progress synchronization: PASS
- My Learning and Continue Learning synchronization: PASS
- Website and app progress parity: PASS
- Video continuity during lesson completion: PASS

## Formal course completion

Native formal completion persisted and synchronized with the website.
Post-commit effect processing reproduced a reconciliation-required state.

B20-COMP-01 remains unresolved.
Formal course completion is excluded from stakeholder release scope.
Stakeholders must not exercise Complete Course.

## Stakeholder examination scope

Native Tutor LMS quiz execution remains pilot-restricted.
Mock Test Pro execution remains pilot-restricted.

Stakeholder demonstration test: 63
Authorized students: 8993 and 8994
Maximum attempts: 20 per student

Original test 62 and its attempt history remain preserved.

## Release restrictions

- Controlled stakeholder demonstration only.
- General Google authentication remains restricted.
- General student registration is not released.
- Administrator authentication remains intentionally restricted.
- General Native Quiz and MTP execution remain restricted.
- Operational completion-effect recovery remains held.
- External notification recovery remains held.
- Payments remain website-only.
- Subscriptions and bundles remain deferred.
- Existing Vimeo limitations remain documented.

## Evidence limitations

Backend contract verification used accepted executable release source.
Fresh production source extraction was not performed.
Exact APK-to-source byte reproducibility was not independently established.
The cumulative automated test suite retains 18 failures.

## Source preservation

The original candidate Markdown and JSON manifests remain unchanged.
Only the 15 qualified candidate paths and this final release manifest
are included in the Build 20 source freeze.

No unrelated working files are included.
