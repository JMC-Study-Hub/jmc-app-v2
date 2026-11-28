# Existing resource inventory

Project: JMC APP DEVELOPMENT — V2  
Date: 28 November 2026 (IST)  
Baseline: CP-019 plus business decisions rounds 1–4 and DD-001  
Status: Working requirements baseline; final design acceptance and technical verification pending.

## Repository and continuity

- V2: https://github.com/JMC-Study-Hub/jmc-app-v2 ; local `D:\Development\Projects\jmc-app-v2`; branch `main`.
- P1.01-A: user supplied Codex read-only audit: HEAD `c4ca8878868164fbfb3e5a147fdfb6098f1bb59e`, local origin/main tracking ref matched, clean working tree, seven tracked files; remote state not checked in that audit.
- Phase 0 completed 27 November 2026 per the project handoff. Commit `c4ca887` records the documentation closeout. CP-015 is referenced in the handoff, but its text was not located in the available local records. The [project status](../PROJECT_STATUS.md) preserves the earlier CP-014 snapshot and its `d82e9b8` reference.
- Tracked files: README.md, .gitignore, docs/MASTER_SOP_AND_CONTEXT_TRANSFER.md, docs/PROJECT_STATUS.md, docs/00-environment/{ENVIRONMENT_SETUP,TOOLCHAIN_VERSIONS,TROUBLESHOOTING}.md.
- Diagnostic project external: `D:\Development\Sandbox\flutter_diagnostics`. Do not repeat setup.
- Direct ChatGPT GitHub access to V2 returned 404; local Codex/Git workflow is preferred. No remote write has been performed.

## Resources

| ID | Resource | Evidence / location | Disposition |
|---|---|---|---|
| RES-001 | V1 Flutter source | https://github.com/jmcstudyhub-ctrl/jmc-study-hub-app ; private; assistant previously read metadata, pubspec and tree; HEAD 474123e44c733e8fcc97c4a8f6922a7188a21812 | Optional reference; user cannot access locally; recovery deferred |
| RES-002 | JMC Student Accounts | Legacy ZIP shared in project; historical version 1.6.0 | Backend Engineering to audit; current installed version/source unverified here |
| RES-003 | JMC Mobile Courses Connector | Legacy ZIP shared; historical candidate 0.3.8-03b-REVIEW-ONLY | Replacement planned; audit before reuse |
| RES-004 | Mock Test PRO | ZIP reported shared in Backend Engineering chat; current version unverified | Deferred implementation; preserve reference |
| RES-005 | UI mockups | Four original PNGs linked in the [design register](UX_FLOWS_AND_DESIGN_REGISTER.md#recovered-references) | Recovered; individual historical approval unverified; DD-001 selected |
| RES-006 | Postman collections | Location/existence unconfirmed | Collect only when needed |
| RES-007 | Prior API findings | Historical docs and V1 handover | Not verified runtime contracts |
| RES-008 | Quiz implementation | V1 handover reports mock and read-only overview code | No proven real attempt lifecycle |
| RES-009 | Historical documents | JMC_APP_MASTER.md, JMC_APP_PROGRESS.md, JMC_APP_API_MAP.md recovered in library | Older instructions superseded by V2 |
| RES-010 | CP-015 | Referenced in handoff; absent from audited checkout | Record gap; nonblocking |
| RES-011 | Tutor LMS developer docs | Seven collected PDFs listed below | Backend Engineering owns interpretation and compatibility tests |
| RES-012 | Current hosting and backend | WordPress admin, GoDaddy and cPanel accessible to Rahul | Read-only inventory; no production modifications |
| RES-013 | Figma | Native prototype not yet created | Next design milestone |
| RES-014 | Play Console | Eligibility and account status not established in this conversation | Immediate release risk |

## Tutor LMS documentation collected (CP-019)

1. Introduction to REST API
2. Action Hooks
3. Filter Hooks
4. REST API — Free
5. REST APIs — Pro
6. Create a Custom Payment Gateway
7. Register Custom Fields in Tutor LMS Course Builder

The original PDFs and plugin ZIPs are not included in this package. Their collection is reported by the project handoff; detailed contents and current compatibility are delegated to Backend Engineering.

## V1 historical evidence

Package `jmc_study_hub`, version `1.0.10+10`, Dart constraint `^3.14.0` were previously verified from pubspec. Historical local paths `~/Documents/jmc_study_hub`, `~/Desktop/JMC_Backups`; user cannot access former Mac, Android device or old repository locally. Historical commits 7224f7c, 5c8153c, b3a6a7c, 92a33db, 48592b3, ef9834a, 474123e were supplied in handover; only HEAD was independently checked in this conversation. Prior findings include bearer authentication, secure storage, course data, lesson reading/video/completion and tests; runtime success not established by source tree. Historical Tutor LMS compatibility reference 4.2.1 is not current version evidence.

Reported hosting: GoDaddy Web Hosting Plus Launch, 2 vCPU, 4 GB RAM, 100 GB NVMe, Apache 2.4.69, PHP 8.3, MariaDB 10.11, entry processes 100 and total processes 115. Reported website payment: Razorpay via native Tutor LMS ecommerce, individual courses; subscription planned next year. Reverify before implementation. Staging not yet confirmed; request separate staging or safe isolated environment before write tests.

## Resource handling

Collect detailed resources just in time per module; early risk investigation is mandatory. No requirement to recover every historical artifact before progressing. Preserve original references; exclude credentials, tokens, student records, database dumps and proprietary plugin packages from this documentation commit. No production changes or Flutter implementation performed in this chat.
