# Sitemap and screen inventory

Project: JMC APP DEVELOPMENT — V2  
Date: 28 November 2026 (IST)  
Baseline: CP-019 plus business decisions rounds 1–4 and DD-001  
Status: Working requirements baseline; final design acceptance and technical verification pending.

## Information architecture

App initialization (SCR-01) → public Home, with session restoration. Five persistent main destinations (BD-002):

| Destination | Children / navigation |
|---|---|
| Home | SCR-02; competitive exam promotions, categories, search, featured courses, enrolled Continue Learning, notifications, optional articles |
| Courses | SCR-03 → SCR-05, with SCR-04 for search and filters and SCR-06 for designated previews; authentication gate at purchase → SCR-11/12 |
| Tests | SCR-36; Coming Soon if tests unavailable; future SCR-27–29 |
| My Learning | SCR-13 → SCR-14 → SCR-15/16 → SCR-17; course quizzes SCR-21/22/37/23 if feasible |
| Account | SCR-30 → SCR-07–10 or SCR-18/19/24/35; SCR-20/34; logout |

Global services: notifications, secure session management, network recovery, search, loading and interaction feedback. Guest My Learning shows sign-in invitation; authenticated without enrolment shows empty state and course discovery; enrolled shows authorized courses. Account hub changes by auth state. Tests tab remains visible; course quizzes are logically distinct from future Mock Test PRO.

## Master screen register

| ID | View | Owning module (MOD-) | Access | Priority |
|---|---|---|---|---|
| SCR-01 | Application initialization | 14 | All | P0 |
| SCR-02 | Homepage | 03 | All | P0 |
| SCR-03 | Course catalogue | 04 | All | P0 |
| SCR-04 | Search and filters | 04 | All | P0/P1 (launch scope to confirm) |
| SCR-05 | Course details | 05 | All | P0 |
| SCR-06 | Public course preview | 05/07 | All | P0 (BD-008 access; separate view optional) |
| SCR-07 | Login | 01 | Guest | P0 |
| SCR-08 | Registration | 01 | Guest | P0 |
| SCR-09 | Account verification | 01 | As required | P0 |
| SCR-10 | Password recovery | 01 | All | P0 |
| SCR-11 | Checkout | 15 | Authenticated | P0 |
| SCR-12 | Payment status | 15 | Authenticated | P0 |
| SCR-13 | My Learning | 06 | All | P0 |
| SCR-14 | Course curriculum | 07 | Enrolled / permitted preview | P0 |
| SCR-15 | Reading lesson | 07 | Enrolled / permitted preview | P0 |
| SCR-16 | Video lesson | 08 | Enrolled / permitted preview | P0 |
| SCR-17 | Learning progress | 10 | Enrolled | P0 |
| SCR-18 | Student profile | 11 | Authenticated | P0 |
| SCR-19 | Settings and account deletion | 17 | Authenticated | P0 |
| SCR-20 | Help and support | 21 | All | P0 |
| SCR-21 | Quiz overview | 09 | Enrolled | Conditional |
| SCR-22 | Quiz attempt | 09 | Enrolled | Conditional |
| SCR-23 | Quiz results | 09 | Enrolled | Conditional |
| SCR-24 | Order history | 16 | Authenticated | P1 |
| SCR-25 | Notifications | 12 | As applicable | P0 (push mandatory; inbox scope TBD) |
| SCR-26 | Blog and articles | 19 | All | P1 |
| SCR-27 | Mock test catalogue | 13 | TBD | P2 |
| SCR-28 | Mock test attempt | 13 | Authorized | P2 |
| SCR-29 | Mock test results | 13 | Authorized | P2 |
| SCR-30 | Account hub | 02/11/17 | All | P0 |
| SCR-31 | Individual article | 19 | All | P1 |
| SCR-32 | Certificates | 18 | Eligible | P2 |
| SCR-33 | Live class schedule | 20 | TBD | P2 |
| SCR-34 | Legal and privacy policies | 21 | All | P0 |
| SCR-35 | Individual order details | 16 | Authenticated | P1 |
| SCR-36 | Tests landing | 13 | All | P0 |
| SCR-37 | Quiz review and submission | 09 | Enrolled | Conditional |

A view may be a route, tab, bottom sheet, dialog or component. Final visual acceptance remains pending. SCR-06 access and SCR-25 priority have been aligned with BD-008 and BD-020; standalone preview/inbox implementation details remain open. SCR-37 was appended after recovery of quiz mockup.
