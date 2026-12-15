# JMC APP DEVELOPMENT — V2: Master SOP and context transfer

For the current Flutter baseline, acceptance evidence and recovery procedure, see the [Flutter Master SOP and Context Transfer, 15 December 2026](05-implementation/FLUTTER_MASTER_SOP_AND_CONTEXT_TRANSFER_2026-12-15.md).

## Current handoff — P1.DOC-01, 28 November 2026

Phase 0 completed on 27 November 2026 per the project handoff. The local Phase 0 documentation closeout is `c4ca887`, which matched the local `origin/main` tracking ref at consolidation. The `d82e9b8` references below describe the earlier CP-014 snapshot. CP-015 is referenced in the handoff, but its text was not found in the available local records. Its contents remain unknown.

Phase 1 is ongoing. The extracted baseline records CP-016 and CP-019 decisions, BD-001–BD-020 and DD-001. The app is a guest-first marketplace and learning platform. Guests can browse prices, curriculum and designated free lessons without signing in. Purchase requires authentication, existing students use their JMC Study Hub credentials, and learning access follows course-specific enrolment. The three access states are guest, registered and enrolled.

The design and functional engineering tracks run in parallel using shared module, screen and state IDs. Design starts with a Figma foundation and clickable prototype. DD-001 uses UI-REF-001 as the primary homepage reference, with selected elements from other mockups. Ranjan Sir retains final design authority. Functional engineering investigates backend contracts independently. Plan replacement WordPress integration plugins for student accounts and mobile courses, preserving production data and legacy plugin operation. Prefer native WordPress and Tutor LMS APIs and hooks, and verify gaps before designing custom endpoints.

The public Google Play Store launch target is **25 December 2026**. Push notifications and bidirectional website/app learning progress synchronization are mandatory. Mock Test PRO is deferred. Tutor LMS quiz implementation is conditional on verified feasibility, and the Tests tab remains visible with a Coming Soon state if test functionality is unavailable. Launch scope approval, payment compliance, Play Console readiness and critical integration verification remain open.

### Phase 1 baseline documents

- [Resource inventory](01-requirements/RESOURCE_INVENTORY.md)
- [Business decisions and governance requirements](01-requirements/BUSINESS_DECISIONS.md)
- [Requirements specification](01-requirements/REQUIREMENTS_SPECIFICATION.md)
- [Sitemap and screen inventory](01-requirements/SITEMAP_AND_SCREEN_INVENTORY.md)
- [UX flows and design register](01-requirements/UX_FLOWS_AND_DESIGN_REGISTER.md)
- [Dependencies and launch risks](01-requirements/DEPENDENCIES_AND_LAUNCH_RISKS.md)

Start the Figma foundation and connect the guest-to-purchase and enrolled learning journeys while Backend Engineering verifies the critical integrations. Keep the Figma flows conceptual where technical contracts are open.

---

## Historical CP-014 record

Checkpoint CP-014 | 27 November 2026

## Objective and responsibilities
Build a premium, secure, fast, lightweight, maintainable mobile app for https://jmcstudyhub.com, Android first while preserving iOS compatibility. Rahul develops and handles production, has programming/web experience and is new to Flutter. Ranjan Sir retains branding, UI and final design authority. Reuse approved mockups; navy #142D47, yellow #F2D94E, pale lemon #FFFDEB, white #FFFFFF. Do not restart branding.

## Context and constraints
Previous prototype was on Mac; discontinued after disproportionate effort, particularly Tutor LMS quiz integration. Preserve historical source/plugins/findings, audit before reuse. New Windows machine i7-10510U, 4 cores, 8 GB RAM. Prefer VS Code, browser tools, physical phone. No emulator, Docker, standalone Gradle/Dart, or unnecessary services. No Flask/Django middleware without architectural justification.

Existing backend: WordPress, Tutor LMS Pro, JMC Student Accounts, JMC Mobile Courses Connector, Mock Test PRO, Vimeo, existing student accounts/enrolments/learning data. These are reported inventory, not verified API capabilities. Preserve production data; avoid unapproved production changes. Never invent endpoints, responses, capabilities or test outcomes.

## Method and roadmap
0 environment setup; 1 requirements and functional inventory; 2 architecture/UML/dependencies; 3 backend audit/API gap analysis; 4 API contracts and independent verification; 5 minimal functional Flutter implementation; 6 automated testing and verification; 7 approved UI integration; 8 acceptance and release. Test vertical slices incrementally. Investigate quizzes, authentication, secure video early. No feature implementation in Phase 0 or before relevant requirements/contracts are verified. Native iOS build requires macOS environment later.

## Working SOP
Keep instructions concise, combine related checks, use exact commands, explain mobile-specific concepts, verify actual outputs before declaring success. User explicitly objected to three hours spent on granular setup; defer optional administration and avoid needless repeated screenshots. Maintain decision log, evidence, blockers and next action. Do not commit credentials, tokens, cookies, signing keys or sensitive student data. Use private repository and approved access; keep Codex sandbox/approvals.

## GitHub infrastructure
Organization JMC-Study-Hub; private repository jmc-app-v2; main; verified initial c73244e and documentation d82e9b8; clone/push/pull succeeded. Git identity Rahul; HTTPS Credential Manager. Conventional Commits proposed: docs, feat, fix, test, refactor, chore, ci. Main plus short-lived branches preferred for simplicity, branching policy not finalized. Separate backend/legacy repositories proposed, not confirmed created.

Private Project JMC APP DEVELOPMENT — V2. Four views created: Master Backlog table, Development Board board, Project Roadmap timeline, QA & Verification table. Individual view settings not fully verified. Organization fields Priority, Effort, Start date, Target date added. Phase, Work Type, Module proposed; Module grouping observed, full options not confirmed. Status: Backlog (default), Ready, In Progress, Blocked, Verification, Done. Done requires acceptance evidence. Intended filters: master grouped Phase, QA grouped Module and status:Verification. No arbitrary deadlines. Four enabled workflows observed: auto-add sub-issues, auto-add to project (jmc-app-v2, is:issue is:open), item added (Backlog), reopened (Ready). Other default workflows observed disabled; separate sync-with-issue-status toggle not visible in final screenshot. Runtime automation test deferred. Repository-level automatic issue closure not reviewed. Manually close issues after verified completion; do not equate merge with verification. Populate issues/milestones during requirements phase.

## Verified technical baseline
See 00-environment/ENVIRONMENT_SETUP.md, TOOLCHAIN_VERSIONS.md, TROUBLESHOOTING.md. All essential Android debug checks passed: doctor, SDK/license, VS Code integration, ADB authorized POCO M7 Android 16, Gradle debug APK, app installed and running counter 8, user confirmed hot reload retained state and q terminated, flutter analyze no issues, flutter test 1/1. Postman Web public echo 200 OK and test 1/1; Codex read-only repository inspection matched. NDK 28.2.13676358 and phone installation restrictions resolved. Existing SDKs retained on C:; caches/projects on D:. No actual JMC Flutter source created.

## Outstanding and next action
Closeout documents prepared but not yet committed; verify git diff and push, then declare administrative Phase 0 complete with deferred items recorded. No further installations needed for current scope. Release/iOS, production API access, code editing via Codex, exact wrapper/tool revisions, actual cache usage, IDE formatting/breakpoint checks, and GitHub automation behavior not independently verified. Phase 1 begins by inventorying requirements, approved designs, historical prototype and backend artifacts, then prioritize modules and high-risk dependencies. Do not assume previous API test reports are verified.

## Continuation prompt
Continue JMC APP DEVELOPMENT — V2 from checkpoint CP-014. Read this document and the environment SOP, toolchain baseline, troubleshooting and project status. Phase 0 Android debug technical tests passed; confirm closeout commit before marking administrative acceptance. Begin Phase 1 requirements and functional module inventory only. Preserve previous prototype and approved designs, audit backend before reuse, investigate quiz/auth/video risks early. Keep guidance concise, functionality-first and evidence-based; do not begin Flutter feature implementation or overconfigure infrastructure. Ask only for missing material required for the next step.
