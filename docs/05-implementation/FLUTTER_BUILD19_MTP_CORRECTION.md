# B18-MTP-01 — Focused correction candidate for Build 19

Date: 2026-12-23. Proposed release identity: 0.1.18 (19).
Condition: source correction prepared; runtime qualification, APK signing and physical acceptance are pending.
Accepted recovery baseline: main commit 4261f63c84dbe17222b64ae5a9b45e30a36dd822,
tag flutter-v0.1.17-build18. The supplied git archive carries this exact
commit in its ZIP comment and passed its CRC check. Archive SHA-256:
2006024a4d98ed4583bf04b933d89ea3669b1e824c85e350ddb007a1f0761107.

## Defect and change

The confirmed symptom is disruptive exam refresh during answer synchronization.
Source inspection identifies two mechanisms: the initial busy notification runs
before assignment of a save sequence, transiently disabling controls;
the post-save state GET clears hasVerifiedState, which removes the production
active question during an intervening rebuild. In addition, conditional progress
and recovery controls insert/remove children above the question in the scroll list.

- Mark scheduler-driven autosave separately from blocking entry, transition and
  recovery, before the first busy notification. Same-scope, previously verified,
  active question content stays mounted during the ordinary save and state GET.
- Permit local edits during that background operation only under the existing
  authorization, capability, same attempt/section, deadline and suspension checks.
  No second network mutation is admitted. Recheck scheduler eligibility at dispatch;
  an undispatched pending save survives if the app suspends while persisting it.
- A stable, separately sized sync-status row outside the question scroll view
  prevents ordinary status changes and recovery-button appearance from moving or
  recreating the answer widgets. No routine save progress bar or recovery action
  is shown. Genuine recovery remains available; errors use the existing messages.
- Keep the existing 450 ms debounce, 2 s maximum delay, 3-item batch,
  immutable assigned request body, secure scoped journal, exact sequence checks,
  server state GET and explicit reconciliation policy. Do not infer success from
  a local draft or mutate server capabilities. New unassigned edits overlay the
  pending body and authoritative sample. Finish still waits for in-flight
  synchronization, then drains queued answers before section transition/submission.
- Preserve terminal/expiry/authorization hiding and fail-closed behavior following
  unverified recovery. No automatic production mutation replay was introduced.
- Debug-only aggregate counters have no payloads, tokens, identities or endpoint IDs.
- Build 19 script is a version-only derivative of accepted Build 18 private signing
  script; unchanged application ID, signing fingerprint, Dart defines, build entry
  point, security checks and production policy. No Android/Accounts/Courses/backend
  change. Build 18 tag, APK and manifest remain untouched.

## Qualification

Four additional deterministic tests in the existing MTP fixture file:
1. Gated save POST and authoritative GET: numerical editor identity, focus,
   caret, scroll offset, timer, immediate editing, exact assigned bytes, newer
   draft and ordered flush before submission.
2. Failed follow-up reads: fail closed, exact journal across controller restart,
   no automatic production replay, explicit original-body reconciliation.
3. Delayed state sample: question navigation and palette selection persist;
   later selection flushes before one section transition.
4. Revocation during a gated GET: content stays hidden and old response cannot
   restore the flow or change the persisted journal.

The full existing MTP test file remains the targeted qualification suite,
including six question types, exact-byte replay/conflict, server capabilities,
entitlement, time/expiry, recovery and narrow/large-text presentation.
The tests use only in-memory fixture transport and storage.

The engineering executor has no Flutter/Dart SDK or PowerShell runtime; no SDK
installation was performed. The new Dart tests, analyzer and signing script have
not executed here. This is a test-ready source candidate, not an accepted APK.
Apply/check integrity and cross-tree patch reproduction are recorded in the
delivery package. Run the supplied Apply-And-Qualify.ps1 on the established Windows
workspace, then return its qualification logs. Do not sign, push or use production
attempts until the focused qualification passes.

## Release gate

After focused acceptance, privately build with
scripts/build_stakeholder_release_v19.ps1 using existing Java/Android SDK and
approved keystore. Verify package, version, signing, hash and alignment.
Manual physical testing: use sanctioned disposable LocalWP or equivalent
authorized fixture; hold production remaining attempt. Check all six answer
types, rapid selection, delayed sync, scrolling, keyboard/caret, palette, timer,
transition, submit, resume, result and server parity. Do not activate Academic
Completion. Coordinate any production pilot with the owner. No new official
milestone number assigned.

## Continuation

Build 18 remains the preserved production pilot recovery baseline (APK SHA-256
F4C98630436426D1539B0B6956D122DD063686701555C55C03EB5BFE5F258260).
Next: qualify this focused patch on Windows. If a targeted assertion fails, fix only
the affected source/fixture; do not restart cumulative implementation. Separate
backend MTP native pilot acceptance is not invalidated by this UI correction.
Keep independently releasable Accounts/Courses and Academic Completion backend
holds on their own tracks.
