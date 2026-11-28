# Business decision register

Project: JMC APP DEVELOPMENT — V2  
Date: 28 November 2026 (IST)  
Baseline: CP-019 plus business decisions rounds 1–4 and DD-001  
Status: Working requirements baseline; final design acceptance and technical verification pending.

## Recorded decisions

| ID | Area | Decision |
|---|---|---|
| BD-001 | Homepage | Primarily promote competitive exam courses. |
| BD-002 | Navigation | Home · Courses · Tests · My Learning · Account. |
| BD-003 | Tutor LMS quizzes | Decide December scope after technical feasibility investigation. |
| BD-004 | Mock Test PRO | Defer to a subsequent update. |
| BD-005 | Blogs and free educational content | Only if time permits. |
| BD-006 | Course organization | Follow existing website course categories. |
| BD-007 | Enrolled homepage | Public homepage with personalized Continue Learning section. |
| BD-008 | Guest access | Descriptions, prices, curriculum and designated free lessons. |
| BD-009 | Purchase offerings | Match existing website offerings; implementation subject to payment compliance. |
| BD-010 | Tests tab | Retain with Coming Soon message if quiz integration is not ready for December. |
| BD-011 | Lesson navigation | Access any lesson permitted by existing course settings. |
| BD-012 | Completion | Follow existing Tutor LMS course completion rules. |
| BD-013 | Continue Learning | Resume last accessed lesson. |
| BD-014 | Study materials | View within app only; no explicit download option. |
| BD-015 | Progress | Mandatory bidirectional website/app synchronization. |
| BD-016 | Existing students | Use existing JMC Study Hub credentials. |
| BD-017 | Registration | Follow existing website registration process. |
| BD-018 | Profile | View and edit fields permitted by website. |
| BD-019 | Support | Follow existing website support channels. |
| BD-020 | Notifications | Push notifications mandatory for December launch. |

## Governance requirements

| ID | Requirement |
|---|---|
| BR-001 | Public course marketplace plus student learning platform. |
| BR-002 | No compulsory login on app launch. |
| BR-003 | Authentication required before course purchase. |
| BR-004 | Guest, registered and enrolled states. Enrolment is course-specific. |
| BR-005 | Android first; preserve iOS compatibility. |
| BR-006 | Target public Google Play launch 25 December 2026; not a guaranteed date. |
| BR-007 | Preserve existing branding and approved references. |
| BR-008 | Premium lightweight loading and interaction feedback; no artificial delay. |
| BR-009 | Parallel design and functional engineering tracks using shared IDs. |
| BR-010 | Preserve production users, enrolments and learning data. |
| BR-011 | Develop replacement accounts and courses integration plugins; preserve legacy references. |
| BR-012 | Prefer native WordPress/Tutor LMS APIs and hooks; verify compatibility. |
| BR-013 | No privileged backend credentials in Flutter. |
| BR-014 | GitHub is authoritative technical record. |
| BR-015 | Ranjan Sir retains final design authority; Rahul owns engineering and production. |

DD-001 uses UI-REF-001 as the primary homepage reference and draws selected elements from other references. The direction is selected for prototyping and awaits final visual approval. See the [design register](UX_FLOWS_AND_DESIGN_REGISTER.md).

These decisions are recorded from the Phase 1 conversation; separate owner approval of final design and proposed launch scope remains outstanding. BR IDs are documentation labels assigned during consolidation.
