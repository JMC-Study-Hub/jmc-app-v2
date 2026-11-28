# Requirements specification

Project: JMC APP DEVELOPMENT — V2  
Date: 28 November 2026 (IST)  
Baseline: CP-019 plus business decisions rounds 1–4 and DD-001  
Status: Working requirements baseline; final design acceptance and technical verification pending.

## Scope and access

Public marketplace and student learning platform. The three access states are guest, registered (signed in without enrolment in the relevant course) and enrolled (signed in with enrolment in that course). Guests can browse, inspect prices and curriculum, and access designated free lessons. Signed-in users can purchase and manage their accounts. Enforce course-specific permissions server-side and preserve the intended destination through authentication. December scope remains subject to approval and feasibility. See the [business and governance register](BUSINESS_DECISIONS.md).

## Functional module inventory

P0 = proposed launch-critical (push notifications and other explicitly mandated business decisions remain confirmed); P1 = capacity dependent; P2 = future candidate; Conditional = feasibility decision pending. The [screen register](SITEMAP_AND_SCREEN_INVENTORY.md) lists owning modules. The screen column below also includes views that support a module's behavior. Dependencies are hypotheses, not verified API support.

| ID | Module / purpose | Access | Required functionality | Screens (SCR-) | Expected dependency | Priority | Outstanding decision |
|---|---|---|---|---|---|---|---|
| MOD-01 | Authentication and registration | Guest / account recovery | Existing login, registration, verification and recovery | 07,08,09,10 | WordPress / replacement accounts plugin | P0 | Exact registration and recovery rules; authentication architecture |
| MOD-02 | Session management | Authenticated | Restore, renew, expire and revoke sessions; logout | 01,07,30 | Replacement accounts plugin | P0 | Token/session contract; revocation |
| MOD-03 | Home and dashboard | All | Competitive exam discovery, promotions, categories, enrolled Continue Learning | 02 | WordPress / Tutor LMS | P0 | Dynamic content ownership and section order |
| MOD-04 | Course catalogue | All | Browse website categories, search, filters, pagination | 03,04 | Tutor LMS | P0 | Taxonomy, public API and filter support |
| MOD-05 | Course details | All | Descriptions, pricing, curriculum and designated free previews | 05,06 | Tutor LMS | P0 | Preview rules, pricing and purchase availability |
| MOD-06 | My Learning | All; data authenticated | Enrolled course list, guest sign-in and empty state | 13 | Tutor LMS | P0 | Entitlement contract |
| MOD-07 | Curriculum and lessons | Enrolled / designated public preview | Course rules, reading and permitted materials in app; no download option | 06,14,15 | Tutor LMS / replacement courses connector | P0 | Content types, authorization and secure material rendering |
| MOD-08 | Secure video playback | Enrolled / designated public preview | Authorized playback, buffering and error recovery | 16 | Vimeo / Tutor LMS | P0 | Secure mobile playback feasibility |
| MOD-09 | Tutor LMS quizzes | Enrolled | Instructions, attempts, answers, review, submission and results according to settings | 21,22,23,37 | Tutor LMS | Conditional | Real attempt lifecycle, supported question types, timers and grading |
| MOD-10 | Learning progress | Enrolled | Tutor LMS completion rules; resume last lesson; bidirectional progress | 02,13,14,15,16,17 | Tutor LMS | P0 | Authoritative records, resume tracking and conflict handling |
| MOD-11 | Student profile | Authenticated | View/edit website-permitted fields | 18,30 | WordPress / accounts plugin | P0 | Editable fields and validation |
| MOD-12 | Push notifications | As applicable | Permission, device registration, delivery and navigation | 02,25 | Notification service / backend; FCM candidate | P0 | Provider, guest opt-in, categories, targeting and privacy |
| MOD-13 | Mock Test PRO and Tests landing | All for landing; future test access TBD | Retain Tests landing with Coming Soon if functionality is unavailable; defer Mock Test PRO catalogue, attempts and scoring | 27,28,29,36 | Mock Test PRO for deferred functionality | P2; SCR-36 P0 | Future test access rules |
| MOD-14 | Application foundation | All | Startup, navigation, connectivity, state handling | 01, global | Flutter / session services | P0 | Initialization and shared error handling |
| MOD-15 | Commerce and payments | Authenticated | Match website offerings, compliant checkout, payment and enrolment verification | 11,12 | Tutor LMS ecommerce / payment system | P0 | Play policy, purchase flow, reconciliation, refunds |
| MOD-16 | Orders and transactions | Authenticated | Purchase history and order details | 24,35 | Commerce backend | P1 | Authoritative transaction data |
| MOD-17 | Account settings and privacy | Authenticated | Settings, privacy, deletion | 19,30 | WordPress / accounts plugin | P0 | Deletion and retention process |
| MOD-18 | Certificates | Eligible students | View earned certificates if required | 32 | Tutor LMS | P2 | Business need and availability |
| MOD-19 | Blog and public content | All | Article list and reading | 26,31 | WordPress | P1 | Capacity and public content scope |
| MOD-20 | Live learning | TBD | Class schedules and joining instructions | 33 | Tutor LMS / existing class platform | P2 | Existing arrangements and access model |
| MOD-21 | Help and support | All | Existing support channels and policy content | 20,34 | WordPress / existing support channels | P0 | Exact channels and policy URLs |

## Non-functional requirements

- Premium native-feeling responsive UI, accessible text/contrast, interaction feedback and consistent navigation; final design authority with Sir.
- Lightweight branded startup animation, skeletons, refresh, empty/error/retry and submission states; never introduce artificial waiting. Respect reduced-motion preferences where practical.
- Android first, iOS compatible architecture; avoid unnecessary WebViews and resource-heavy dependencies. Quantitative size, startup time and latency targets remain to be agreed and measured on a physical device.
- HTTPS, secure credential/token handling, least privilege, server-side course/lesson authorization, no privileged secrets in Flutter or repository. Redact personal data and tokens from diagnostics.
- Existing WordPress/Tutor LMS learning and identity data remain authoritative; proposed single-source-of-truth approach subject to backend audit. No independent mobile learning database that conflicts with LMS progress.
- In-app materials only; no explicit download option. This does not guarantee prevention of screenshots or extraction. Authorization and caching policy to be designed.
- Prevent accidental duplicate payment, completion and quiz submissions; recover safely after interruption and verify authoritative server status. No fabricated progress or purchase success.
- Testable vertical slices; API contracts verified independently before functionality is claimed; automated and physical-device tests before acceptance.
- No production plugin modifications during Phase 1; use approved staging/test environment. Preserve existing student data.

## Draft acceptance criteria (not executed)

| AC ID | Modules | Observable outcome |
|---|---|---|
| AC-01 | 14,03,04,05 | Fresh guest opens Home without login; browses real categories/course details and permitted previews; restricted lesson access denied server-side. |
| AC-02 | 01,02,11,17 | Existing credentials work; new registration follows website rules; permitted edits synchronize; logout/revocation and recovery behave correctly; deletion flow meets approved policy. |
| AC-03 | 15,06 | Auth required at purchase; selected course preserved; successful authoritative payment/enrolment grants correct course; failure or duplicate callback does not grant incorrect/duplicate enrolment. |
| AC-04 | 07,08 | Enrolled user accesses only permitted lessons; study material viewable in app without download control; unauthorized access and expired video access rejected. |
| AC-05 | 10 | Completion on website appears in app and vice versa after appropriate refresh; resume opens last accessible lesson; course completion rules preserved. |
| AC-06 | 09 | If included, real authorized quiz attempt, answer submission, timing, grading and results match Tutor LMS settings and survive expected recovery scenarios. |
| AC-07 | 12 | With permission, test device receives relevant push notification; denied permission handled gracefully; tapped notification navigates to appropriate authorized destination. |
| AC-08 | 14, all | Loading, empty, offline, retry and processing states are clear; no artificial wait; no duplicate actions; usable on target physical device. |
| AC-09 | 13,21 | Tests tab has actual supported functionality or approved Coming Soon state; support and policies use approved existing channels. |
| AC-10 | All | Prototype reviewed by Sir; verified functionality integrated with accepted UI; release compliance and publishing eligibility confirmed. |

Detailed module-specific criteria and test evidence will be added during implementation. This document is not evidence that any test passed.
