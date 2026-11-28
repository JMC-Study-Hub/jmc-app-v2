# UX flows and design register

Project: JMC APP DEVELOPMENT — V2  
Date: 28 November 2026 (IST)  
Baseline: CP-019 plus business decisions rounds 1–4 and DD-001  
Status: Working requirements baseline; final design acceptance and technical verification pending.

## Design decisions

| ID | Decision | Status |
|---|---|---|
| DD-001 | Combined homepage using UI-REF-001 as primary reference; selected elements of others | Selected for prototyping; final approval pending |
| DD-002 | Navy #142D47 | Established brand |
| DD-003 | Yellow #F2D94E | Established brand |
| DD-004 | Pale Lemon #FFFDEB | Established brand |
| DD-005 | White #FFFFFF | Established brand |
| DD-006 | Recovered native curriculum and quiz mockup as reference | Recovered; technical feasibility pending |
| DD-007 | Clickable Figma prototype | Required; not created |

## Recovered references

- [UI-REF-001 Integrated Homepage](../design/references/UI-REF-001_Integrated_Homepage.png) — marketplace and learning layout, promotional banners, enrolled cards and Continue Learning.
- [UI-REF-002 Homepage Concepts](../design/references/UI-REF-002_Homepage_Concepts.png) — candidate elements from B (learning hub), C (preparation focus) and D (personalized dashboard), with A as an editorial reference.
- [UI-REF-003 Category Homepage](../design/references/UI-REF-003_Category_Homepage.png) — category cards and quick-access layout.
- [UI-REF-004 Native Quiz Flow](../design/references/UI-REF-004_Native_Quiz_Flow.png) — curriculum, quiz intro, attempt, review and results.

Original PNGs in `../design/references/`. Individual historical approval status unverified; do not equate DD-001 selection with Sir's final approval. Preserve rounded cards, typography direction, subtle elevation, rich imagery, yellow progress and active navigation treatment. Exact font, spacing, dimensions, logo assets and accessibility review remain open. Placeholder labels/data must be identified as such in prototype.

## Homepage section register (proposed order)

| ID | Section | Visibility |
|---|---|---|
| HP-01 | Brand header and notification access | All |
| HP-02 | Contextual welcome | All |
| HP-03 | Global search | All |
| HP-04 | Competitive exam promotional carousel | All |
| HP-05 | Explore by category | All |
| HP-06 | Quick access shortcuts | All; only valid destinations |
| HP-07 | My Enrolled Courses | Enrolled |
| HP-08 | Continue Learning | Enrolled |
| HP-09 | Discover New Courses | All |
| HP-10 | New batch promotions | All |
| HP-11 | Latest articles | Capacity dependent |
| HP-12 | Bottom navigation | All |

Website category structure previously reported: Exam Preparation (UGC-NET, CUET PG, CUET UG, PRO Coming Soon), JMC, Research, AI & Creativity. Treat as provisional until current website/taxonomy inspection confirms. Dynamic categories preferred. Free Exam, Doubt Class and Mentorship shortcuts from mockups need business confirmation; do not implement unapproved features.

## Navigation journeys

- Guest purchase: SCR-01 → 02 → 03/04 → 05 → optional 06 → 07/08 (09 if required) → 11 → 12 → 13. Preserve chosen course through authentication; use approved compliant payment model; verify payment and enrolment on server before access.
- Registered purchase: 02 → 03/05 → 11 → 12 → 13. Check existing enrolment before purchase. Failed or pending payment gets recovery rather than false success.
- Enrolled: 02 Continue Learning → last permitted lesson 15/16, or 13 → 14 → 15/16 → 17. Respect Tutor LMS navigation/completion rules; synchronize progress with website. If last lesson unavailable, proposed fallback curriculum with clear explanation.
- Quiz (conditional): 14 → 21 → 22 → 37 → 23. Timer, previous/next, question palette, review and results according to actual settings; server validation and authoritative grading. Unsupported question types or delayed feedback must be handled according to verified rules.
- Recovery: error → retry or reauthenticate → preserve intended destination → verify server outcome → resume; no duplicate requests.
- Account: 30 → 07/08 or 18/19/20/34; permitted profile changes and logout; guest support accessible.
- Tests: 36 → Coming Soon if unavailable; future 27–29. Do not simulate functioning tests in release.
- Push (mandatory per BD-020, flow proposed): permission/device registration → relevant notification → permitted destination; handle guest, expired session and denied permission.

## Shared UI states

| ID | State | Example |
|---|---|---|
| ST-01 | Initialization | Branded startup, no artificial wait |
| ST-02 | Initial loading | Skeleton/shimmer course list |
| ST-03 | Data available | Normal content |
| ST-04 | Empty | No enrolments/search results, useful CTA |
| ST-05 | Background refresh | Keep existing data where safe |
| ST-06 | Processing | Login/payment/quiz submit; disable duplicate action |
| ST-07 | Success | Authoritative confirmation |
| ST-08 | Validation failure | Inline form feedback |
| ST-09 | Network/server error | Explain and retry |
| ST-10 | Authentication required | Preserve intended destination |
| ST-11 | Access denied | Explain restriction without exposing content |
| ST-12 | Offline/interrupted | Video/quiz recovery; do not claim offline support |

Use lightweight branded animation, smooth transitions and responsive feedback. Loading states must be prototyped alongside success states. Frame naming: `SCR-03 / ST-02 / Skeleton Loading`.

## First Figma prototype plan

Original proposed 16-frame scope: SCR-01,02,03,05,07,08,11,12,13,14,16,15,21,22,23,30. Add SCR-36 for confirmed Tests navigation, SCR-06 for guest preview, SCR-37 for quiz review and representative SCR-25 notification flow; create guest/registered/enrolled homepage variants and selected loading/error/empty variants. These are proposed additions, not completed designs. Reuse components and existing assets. Prototype checkout is conceptual until compliant payment model verified.

Design track: foundation → homepage variants → course marketplace → authentication/purchase → learning → tests/account/notifications → clickable connections → Sir review. Functional engineering proceeds independently using same IDs. No native Figma file/link yet.

## Feedback register

| Reference | Feedback / decision | Status |
|---|---|---|
| CP-016 | Public marketplace, three user states, premium loading, clickable Figma | Confirmed project requirements |
| DD-001 | Combined historical homepage direction | Selected for prototype |
| Pending | Sir review of homepage, navigation and prototype | Not yet obtained |

Record future feedback with date, affected SCR/DD ID, decision, owner, status and prototype revision/link. Do not mark approved without explicit acceptance.
