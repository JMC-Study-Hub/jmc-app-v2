# Project status

## Flutter development milestone, 15 December 2026

- Secure Android Vimeo playback and captions are integrated into the unified lesson screen above Rich Reader. Controlled physical playback acceptance passed 11/11, with all six approved pilot videos playing across the controlled runs. Standalone playback still requires current server eligibility and a fresh grant. Production video activation and completion writes remain outside this milestone.
- LocalWP native progress and formal completion passed 18/18 physical acceptance checks. Completion uses Tutor LMS state, refreshes curriculum and `next_item_id`, and reflects Content Drip changes. An ambiguous response, including HTTP 302, triggers one read-only reconciliation with a manual status check available if needed.
- Shared branding, Home and Course Discovery, the eight consolidated screen refinements, and the guest My Learning and profile menu are integrated. Guest and profile menu verification passed eight focused widget tests. The archived course-details test also passes after scrolling to its genuine category and tag chips.
- The native quiz foundation is read-only. It shows an authorized overview and supports fixture practice for Single Choice, Multiple Choice, Matching and Ordering. Native attempt creation, submission, grading and persistence await backend contracts and a coordinated acceptance run.

See the [15 December Flutter Master SOP and Context Transfer](05-implementation/FLUTTER_MASTER_SOP_AND_CONTEXT_TRANSFER_2026-12-15.md) for the six signed APK checksums, release restrictions, remaining dependencies and next steps.

## FL-CP-007 Accounts contract foundation, 3 December 2026

The offline Dart contracts follow Accounts 0.5.0-rc.1 and its source-defined handoff. Every route below uses the prefix `/wp-json/jmc-mobile/v1`. Bearer requirements are contract metadata for a future Accounts transport.

Tasks 33–37 cover the typed contract, in-memory Accounts repository and session lifecycle, simulated authentication screens, and session-aware Home, Account, Profile, Settings and My Learning. Guest and the fixture catalogue are the defaults. Authentication simulation requires a debug build and explicit selection with the fixture catalogue. Simulated identity carries no enrollment or entitlement. Local sign-out clears identity independently of simulated remote revocation.

Automated evidence across the tasks was 152/152, 166/166, 186/186, 208/208 and 233/233 respectively. Milestone verification passed Flutter analysis and all 233 tests. The project owner reported 27/27 checks on the POCO M7 offline demonstration. That device run was not repeated during consolidation. MC-CP-003 remains closed at 2 of 10 production dispatches consumed.

| Method and path | Request body | Bearer | Success |
|---|---|---|---|
| GET /app/bootstrap | Omitted | No | 200, configuration and nullable website URLs |
| GET /auth/login/options | Omitted | No | 200, consent fields and version |
| POST /auth/login | Identifier and password, conditional consent | No | 200, session pair and minimal user |
| GET /auth/registration/options | Omitted | No | 200, consent fields and version, native registration flag and nullable registration URL |
| POST /auth/register | Names, email, username, password and confirmation, conditional consent | No | 201, verification required |
| POST /auth/verification/resend | Identifier and password | No | 200, generic acceptance |
| POST /auth/password/forgot | Identifier | No | 200, generic acceptance |
| POST /auth/refresh | Refresh token | No | 200, session pair and minimal user |
| GET /auth/me | Omitted | Yes | 200, minimal user |
| POST /auth/logout | Omitted | Yes | 200, revocation result |
| POST /auth/logout-all | Omitted | Yes | 200, revocation result |
| POST /auth/google/challenge | Omitted | No | 200, nonce and expiry |
| POST /auth/google | ID token and nonce, conditional consent | No | 200, session pair and minimal user |
| POST /auth/google/link | ID token, nonce and password | Yes | 200, link result |
| GET /account/profile | Omitted | Yes | 200, self-profile |
| PATCH /account/profile | At least one of first name, last name or display name | Yes | 200, updated self-profile |
| POST /account/password | Previous password, new password and confirmation | Yes | 200, password changed and reauthentication required |

The source comparison in the handoff confirms that Courses 0.3.1-dev.1 and 0.3.2-dev.1 keep the same successful response DTOs, route registrations and `Accounts::actor(WP_REST_Request)` signature. The newer version adds stricter path-only request validation, native drip initialization checks and conservative paid entitlement checks for refunds and totals.

The milestone includes Courses negative-path fixtures for unexpected query and body input, missing Content Drip dependencies, authoritative content locks, refund and order-total denials, and negative entitlement lookups. These fixtures exercise client response handling. Joint runtime acceptance remains open.

Runtime verification depends on candidate-specific authorization, an isolated LocalWP environment, licensed Tutor dependencies, and native registration, mail, recovery, session and Google checks. Hosted bearer and OAuth flows, joint Courses entitlement enforcement, and final refund policy remain unresolved. SCR-09 remains inline within Registration pending standalone design approval. Account deletion remains unavailable under PD-04, and the final homepage redesign is deferred.

## Current status — P1.DOC-01, 28 November 2026

| Milestone | Status |
|---|---|
| Phase 0 environment setup | Complete as of 27 November 2026 per the project handoff. The documentation closeout commit is `c4ca887`; it matches the local `origin/main` tracking ref. |
| Phase 1 requirements and functional inventory | Ongoing. CP-016 and CP-019 decisions are consolidated into a working baseline with 20 business decisions, 15 governance requirements, 21 functional modules, 37 views, 12 UI state categories, three access states and four historical design references. |
| Figma design foundation and clickable prototype | Next milestone. Build the combined homepage direction from DD-001 and connect the guest purchase and enrolled learning journeys. Final design acceptance is pending. |
| Functional engineering | Parallel track. Backend Engineering owns compatibility and contract verification for replacement WordPress accounts and courses integration plugins and critical learning and commerce dependencies. |
| Google Play Store launch | Target 25 December 2026. Final scope, payment compliance, production access and review timing remain open. |

The app opens into a public marketplace, with course-specific learning access for enrolled students. Push notifications and bidirectional learning progress sync are mandatory. Mock Test PRO is deferred. Tutor LMS quizzes depend on feasibility, with the Tests tab retained and a Coming Soon state if functionality is unavailable.

CP-015 is referenced but its text was not located in the available local records. The `d82e9b8` commit and outstanding Phase 0 items below are preserved as the CP-014 snapshot.

See the [current master handoff](MASTER_SOP_AND_CONTEXT_TRANSFER.md), [design register](01-requirements/UX_FLOWS_AND_DESIGN_REGISTER.md) and [launch risk register](01-requirements/DEPENDENCIES_AND_LAUNCH_RISKS.md).

---

## Historical project status — CP-014

27 November 2026

Phase 0: technically operational for Android debug development. Eight of ten setup milestones completed; documentation prepared, commit and final administrative acceptance pending.

| Milestone | Status |
|---|---|
| 0.1 Installation audit | Complete |
| 0.2 Flutter / Android configuration | Complete |
| 0.3 VS Code integration | Complete at configuration level |
| 0.4 Git / GitHub / Projects infrastructure | Configured; automation runtime test deferred |
| 0.5 Physical device | Complete |
| 0.6 Postman | Complete for public test |
| 0.7 Codex | Complete for read-only repository awareness |
| 0.8 Diagnostic build | Complete: build, install, counter, hot reload, analysis, widget test |
| 0.9 Documentation | Closeout package prepared; local merge/commit pending |
| 0.10 Acceptance | Technical pass; administrative sign-off pending |

Repository JMC-Study-Hub/jmc-app-v2 (private); main; last verified commit d82e9b8; local D:\Development\Projects\jmc-app-v2. Diagnostic D:\Development\Sandbox\flutter_diagnostics. No JMC application code created.

Next: commit closeout docs, confirm clean synchronized tree, begin Phase 1 requirements and functional inventory. Deferred GitHub task population and automation test may be completed during Phase 1; no arbitrary dates.
