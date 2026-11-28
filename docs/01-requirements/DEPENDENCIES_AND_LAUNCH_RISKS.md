# Dependencies and launch risks

Project: JMC APP DEVELOPMENT — V2  
Date: 28 November 2026 (IST)  
Baseline: CP-019 plus business decisions rounds 1–4 and DD-001  
Status: Working requirements baseline; final design acceptance and technical verification pending.

## Risk register

| ID | Risk / dependency | Severity (proposed) | Next verification / owner | Status |
|---|---|---|---|---|
| R-01 | Play Console eligibility and review window | Critical | Rahul: account type, creation date, verification, production access, app entry and applicable testing requirements | Open |
| R-02 | Digital course purchase compliance | Critical | Rahul / Backend Engineering: verify current Google Play payment rules and eligible billing models; reconcile existing Razorpay/Tutor LMS checkout | Open |
| R-03 | Authentication and registration | Critical | Backend Engineering: audit current website rules, native hooks, replacement accounts plugin, secure session lifecycle | Open |
| R-04 | Public catalogue, categories and free previews | High | Backend Engineering: verify anonymous routes, taxonomy, pricing and entitlement checks | Open |
| R-05 | Payment-to-enrolment consistency | Critical | Backend Engineering: verify authoritative transaction confirmation, duplicate/failure handling and enrolment | Open |
| R-06 | Tutor LMS quiz lifecycle | Critical | Early technical spike: real attempt, answers, timing, grading, result and permitted feedback; decide BD-003 scope | Open |
| R-07 | Secure Vimeo playback | Critical | Early feasibility: access controls, permitted playback and expired/unauthorized access | Open |
| R-08 | Completion, resume and bidirectional synchronization | Critical | Verify LMS rules, last accessed lesson, authoritative records and cross-platform updates | Open |
| R-09 | Push notification delivery | High | Evaluate FCM (candidate only), permissions, device lifecycle, targeting and navigation | Open |
| R-10 | Safe staging and backend compatibility | High | Confirm installed versions and isolated test environment before write tests | Open |
| R-11 | Account deletion, privacy and content protection | High | Confirm retention/deletion and policy requirements; no explicit downloads; no guarantee against copying | Open |
| R-12 | Design approval and deadline | High | Prototype early, seek incremental feedback, avoid unnecessary redesign | Open |
| R-13 | V1 source unavailable locally | Low | Historical reference only; do not block V2 | Deferred |
| R-14 | GitHub connector cannot access V2 | Low | Local Codex/Git workflow; verify pushed commit | Open, workaround available |

## Launch scope and execution

Target 25 December 2026 public Android launch; 27 calendar days from checkpoint date. Not a delivery forecast. P0 module candidates: MOD-01–08, 10–12, 14–15, 17, 21 (15 modules). MOD-09 conditional; P1 MOD-16,19; P2 MOD-13,18,20. Tests landing SCR-36 is P0 even though Mock Test PRO is deferred. Explicit requirements include guest-first marketplace, shared accounts, mandatory progress sync and push notifications. Blogs/free editorial content conditional; designated free lesson access is a separate confirmed requirement. Full launch scope and any further deferrals require approval, including the launch depth of search and filters (SCR-04, P0/P1 within P0 MOD-04) and the scope of the notification inbox (SCR-25).

Dual track: Design/UX (Figma, feedback, approved references) and functional engineering (architecture, audit, independently verified contracts, minimal interfaces, tests), plus parallel Play Store preparation. Detailed endpoint work is owned by BACKEND ENGINEERING — WordPress, Tutor LMS & Custom APIs. Investigate high-risk integrations early even when implementation later. No feature implementation in this documentation milestone.

## Release policy verification checklist

Current Play policy has not been independently rechecked for this package; do not treat earlier chat citations as current proof. Check official sources and Play Console before committing to launch schedule:

- Production access and testing: https://support.google.com/googleplay/android-developer/answer/14151465 (historically discussed 12 testers continuously opted in 14 days for qualifying new personal accounts; verify applicability).
- Payments: https://support.google.com/googleplay/android-developer/answer/9858738 (evaluate Play Billing, eligible alternative billing, or separately approved consumption-only contingency; no assumption that embedded Razorpay is compliant).
- Account deletion: https://support.google.com/googleplay/android-developer/answer/13327111 (verify requirements and applicable user-facing deletion mechanism).
- Verify current target SDK, signing, privacy policy, Data safety, app content declarations, review lead time and testing requirements. Release account status remains unknown here.

## Backend handoff

Use the [module dependencies and draft acceptance criteria](REQUIREMENTS_SPECIFICATION.md). Prefer native WordPress/Tutor LMS APIs and hooks; custom endpoints only for verified gaps. Replacement WordPress integration plugins for student accounts and mobile courses are planned under CP-019. Distinguish documentation, static source evidence and authenticated runtime tests. Do not invent routes or claim success from mock data. Preserve production records and existing plugin operation.

## Continuity checkpoint (proposed documentation milestone)

- Completed: P1.01-A local audit; historical inventory sufficient; four UI references recovered; 20 business decisions; DD-001 selection; working 21-module/37-view/12-state baseline; sitemap and flows drafted.
- Delegated: backend inventory, plugin architecture, API testing and compatibility to Backend Engineering.
- Pending: documentation commit and push after authorization; native Figma prototype; Sir acceptance; backend feasibility; release eligibility and payment compliance; final Phase 1 closure.
- Prior CP-015 text not found in local audit; CP-016 and CP-019 supersede earlier conflicting planning. Do not invent missing CP-017/018 or assign new official checkpoint number without project coordination.
- Next: Figma design foundation and clickable prototype. See the [current project status](../PROJECT_STATUS.md) for the consolidation handoff.
- Continuation prompt: Continue JMC APP DEVELOPMENT — V2 Phase 1 from CP-019 plus BD-001–020 and DD-001. Read docs/01-requirements and existing master SOP/status. Preserve Phase 0 completion, do not repeat requirements gathering. Review repository evidence and proceed to Figma design foundation/guest-to-purchase and learning prototypes while Backend Engineering verifies critical integrations. Keep launch date a target; distinguish proposed vs confirmed vs verified. Do not modify production or implement Flutter features during this planning milestone.
