# Production User Mode Preview · 12 December 2026

| Release metadata | Value |
| --- | --- |
| APK | `build/releases/production-user-mode-preview/jmc-user-mode-preview-production-2026-12-12.apk` |
| Android application ID | `com.jmcstudyhub.jmc_app_v2.authenticated` |
| Version | `0.1.0` (1) |
| Size | 52,749,094 bytes |
| APK SHA-256 | `C39B22E6047972D4398ABEFE489B6EC1798D96F1F0EF20EB1C12DD903F01B804` |
| Signature | APK Signature Scheme v2, verified with Android SDK `apksigner` |
| Signer certificate SHA-256 | `63FE3A5271C237F48B8557B2ED7B0FA9A1D69C6BEADEB06205AC0B15D1C3803E` |
| Backend | Accounts `0.5.0-preview.4`, Courses `0.3.2-preview.4` |

The preview uses standard HTTPS validation for `https://jmcstudyhub.com/wp-json/jmc-mobile/v1`. Production bootstrap returned HTTP 200 with only `email_login` enabled. The approved learning reads provide My Learning, curriculum, reading lessons, Continue Learning and authoritative progress. Lesson completion, course completion and unsupported capabilities are disabled. Public catalogue browsing is independent of sign-in. Android stores session credentials in a Keystore-encrypted file excluded from backup.

Flutter analysis reported no issues and all 423 regression tests passed. APK inspection verified the package ID, the configured production endpoint, the bundled catalogue and the absence of LocalWP certificate assets and debug packaging. The signed APK installed and launched on Android with no ADB reverse mappings. The installed APK matched the release SHA-256.

The signed-release smoke test passed on Android with pilot 8993. The Terms checkbox started unchecked, production login succeeded after acceptance, My Learning opened course 178430, a reading lesson loaded without a completion action, and logout returned Account to Sign in.

Both approved pilots passed production verification before signing. Pilot 8993 saw course 178430 at 0/44 and pilot 8994 saw course 173275 at 0/312.

The separate Connected Guest Mode fallback is `build/releases/connected-guest-mode/jmc-connected-guest-mode.apk` (51,487,702 bytes). Its SHA-256 matches the accepted artifact, `BD270161E1BC26CA6949ECE961A596D5C6BABB6E16A70106375FC57031CD8056`.

## Build command

Use the existing preview signing environment and keep the signing credentials in the private local terminal.

```powershell
flutter build apk --release --no-pub --target lib/main_authenticated.dart "--dart-define=JMC_AUTH_API_BASE=https://jmcstudyhub.com/wp-json/jmc-mobile/v1" "--dart-define=JMC_APPROVED_AUTH_API_BASE=https://jmcstudyhub.com/wp-json/jmc-mobile/v1" "--dart-define=JMC_AUTH_DESIGNATED_PREVIEW=true"
```
