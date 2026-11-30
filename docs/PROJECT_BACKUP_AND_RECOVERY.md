# JMC App V2 recovery checkpoint

Recovery recorded 30 November 2026 IST. Latest supplied V2 milestone: **P1.DOC-01, 28 November 2026**.

## Backup and access routine

- Keep the ChatGPT Project private or invite named collaborators with Chat access. Reserve Edit access for people who need to manage instructions and files. See [ChatGPT project permissions](https://help.openai.com/en/articles/10169521-projects-in-chatgpt).
- After each milestone, update this recovery guide and the project status with approved decisions, the latest commit, verification evidence, open issues and the next action. Commit a copy of important project instructions and decisions. Keep credentials and student data out of Git.
- Keep an independent copy of the handoff outside ChatGPT and GitHub, such as an encrypted owner-controlled backup of the repository. For eligible accounts, periodically [export ChatGPT data](https://help.openai.com/en/articles/7260999-exporting-your-chatgpt-history-and-data) and store the ZIP privately as a transcript archive.
- To recover, create a private ChatGPT Project named **JMC APP DEVELOPMENT — V2**, add the current Markdown sources from this repository, and recreate the five chats using the starter messages below.

## Current project state

- V2 source of truth: [JMC-Study-Hub/jmc-app-v2](https://github.com/JMC-Study-Hub/jmc-app-v2), private, branch `main`. The separate Mac prototype is historical reference.
- Phase 0 finished on 27 November according to the V2 handoff. Closeout commit `c4ca887` matched the local `origin/main` tracking ref at consolidation. `d82e9b8` is the earlier CP-014 snapshot. GitHub confirmed the Phase 1 handoff at `b8d187f` on `main` before this guide was added.
- Android debug setup passed on the physical POCO M7, including diagnostic APK, install, hot reload, analysis and widget test. Those checks covered the diagnostic app. The handoff records no V2 application feature implementation.
- Phase 1 is ongoing. CP-016 and CP-019, BD-001–BD-020 and DD-001 are recorded. Baseline: 21 modules, 37 views, 12 UI state categories, three access states and four design references. CP-015 remains unavailable.
- Guests browse courses, prices, curriculum and designated free lessons. Purchase requires sign-in. Existing learners use their JMC credentials, with learning access per enrolment.
- Google Play target: 25 December 2026. Push notifications and bidirectional app/website progress sync are mandatory. Mock Test PRO is deferred. Tutor LMS quizzes depend on verified feasibility. Keep Tests visible with Coming Soon where unavailable. Payment compliance, Play Console readiness and final scope approval remain open.

## Resume here

1. Start the Figma foundation from DD-001. Use the original UI-REF-001 Integrated Homepage as the primary reference and selected elements from UI-REF-002–004 as documented. Recover the actual PNGs from `docs/design/references/` before visual matching. Reuse the JMC palette and preserve Ranjan Sir’s final design authority.
2. Connect guest browsing through purchase and enrolled learning in the clickable prototype. Use shared screen and state IDs from the inventory and label steps with open contracts as conceptual. Seek visual approval before implementing the design.
3. In parallel, Rahul and Backend Engineering verify replacement WordPress student-account and mobile-course integrations, authentication, entitlement, secure video, payments/enrolment, notifications, quiz feasibility and two-way progress sync. Verify native WordPress/Tutor LMS APIs and hooks before drafting custom contracts. Preserve production data and legacy plugin operation. Record source, runtime and test evidence separately.
4. Keep the Windows setup and existing GitHub Project board. Continue the requirements and design milestone without repeating Phase 0. Mark work done against acceptance evidence and update the checkpoint after major milestones.

## Project Sources

Add the eleven supplied V2 Markdown files together. Start with the [Master SOP](https://chatgpt.com/library?file_id=libfile_94975b64c0048191af7f57e6738a05c0&account_id=personal), [Project Status](https://chatgpt.com/library?file_id=libfile_184dcea1b74481919cd3eb7b6f2c16cd&account_id=personal), and [UX Flows and Design Register](https://chatgpt.com/library?file_id=libfile_df12cb24383c8191891ecf972ddcff9c&account_id=personal). The six requirements files and three environment files retain detailed decisions, risks, commands and verification evidence. Use their current P1.DOC-01 sections ahead of historical CP-014 instructions.

## Recreate the five project chats

Use the chat names and order Dr. Ranjan recalled. The starter messages below restore each chat’s role from the V2 records.

| Chat | Main sources | Starter message |
|---|---|---|
| 00 Master Chat | JMC_APP_V2_RECOVERY.md, MASTER_SOP_AND_CONTEXT_TRANSFER.md, PROJECT_STATUS.md | Resume from P1.DOC-01. Track decisions, approvals, evidence and blockers across the design and backend chats. Update the recovery checkpoint after each milestone. |
| 01 Environment Setup | ENVIRONMENT_SETUP.md, TOOLCHAIN_VERSIONS.md, TROUBLESHOOTING.md | Carry forward the completed Phase 0 Windows and Android debug setup. Use the recorded toolchain and physical-phone test evidence. Reopen setup only for a specific blocker. |
| Phase 1 Requirement Gathering & UX Finalizing | BUSINESS_DECISIONS.md, REQUIREMENTS_SPECIFICATION.md, SITEMAP_AND_SCREEN_INVENTORY.md, UX_FLOWS_AND_DESIGN_REGISTER.md, RESOURCE_INVENTORY.md | Continue from the consolidated requirements and DD-001. Resolve open scope and UX decisions using the existing module, screen and state IDs. Record approvals for both design and engineering. |
| Figma UI Mockup Designing | UX_FLOWS_AND_DESIGN_REGISTER.md, SITEMAP_AND_SCREEN_INVENTORY.md, original design PNGs | Retrieve UI-REF-001 and the supporting references. Build the DD-001 Figma foundation and connect guest-to-purchase and enrolled-learning flows for Ranjan Sir’s review. |
| Backend Plugin Engineering | DEPENDENCIES_AND_LAUNCH_RISKS.md, REQUIREMENTS_SPECIFICATION.md, RESOURCE_INVENTORY.md, BUSINESS_DECISIONS.md | Verify the existing WordPress and Tutor LMS contracts for replacement account and course integrations. Record tested capabilities and open gaps. Preserve production data and legacy plugin operation. |

## First message for 00 Master Chat

> Continue JMC APP DEVELOPMENT — V2 from P1.DOC-01 (28 November 2026). Read the supplied Master SOP, Project Status and all Phase 1 registers. Phase 0 is complete per handoff. Begin the DD-001 Figma foundation using UI-REF-001 as the primary reference and connect guest-to-purchase and enrolled-learning flows. Coordinate the parallel backend contract verification using shared screen and state IDs. Keep design approval, integration evidence and the Play launch target distinct. Ask only for missing assets or access required for the next step. Update this checkpoint with approvals, evidence, blockers and the next action.

The four reference PNG paths were verified in the Phase 1 commit. The original chat transcripts and any later design work were not recovered in this review. The replacement ChatGPT Project still needs to be created in the signed-in account.
