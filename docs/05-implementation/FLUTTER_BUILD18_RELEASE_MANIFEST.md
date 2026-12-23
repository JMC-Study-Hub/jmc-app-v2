# Flutter Build 18 - Release Manifest

Date: 2026-12-23
Application version: 0.1.17
Build number: 18
Branch: main
Previous source baseline: 28b9987d1e19becd53e25c086389912391c024bb

## Accepted APK

Filename: jmc-stakeholder-0.1.17-18-signed.apk
Size: 59828804 bytes
SHA-256: F4C98630436426D1539B0B6956D122DD063686701555C55C03EB5BFE5F258260

## Signing identity

Certificate: CN=JMC Demonstration, O=JMC Study Hub
Certificate SHA-256: 63fe3a5271c237f48b8557b2ed7b0fa9a1d69c6beadeb06205ac0b15d1c3803e
Key: RSA 3072-bit
APK signature V2: PASS
APK signature V3: PASS
Signing certificate continuity: PASS

## Acceptance evidence

- Flutter tests: 715 passed; 18 inherited failures.
- Focused tests: 105 passed; 1 inherited failure.
- Dart analysis: zero errors.
- Production MTP physical acceptance: reported PASS.
- MTP entitlement acceptance: 8/8 PASS.
- MTP examination lifecycle: reported 11/11 PASS.
- Native synchronization verification: separately tracked.
- Staged patch integrity: PASS.
- Focused credential pattern scan: no matches.
- Unstaged tracked runtime source: none.

## Release restrictions

- Preserve the existing signed APK.
- Preserve application identity and signing certificate.
- Preserve backend-authoritative dynamic authorization.
- Academic Completion production hold remains independent.
- No unauthorized production changes.
- No speculative rebuild.

## Qualification limitation

The cumulative source is preserved as the reported Build 18
working-tree baseline. Byte-for-byte APK reproducibility has
not been independently established.
