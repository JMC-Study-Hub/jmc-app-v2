# Enhanced User Mode Preview · 12 December 2026

| Release metadata | Value |
| --- | --- |
| APK | `build/releases/enhanced-user-mode-preview/jmc-enhanced-user-mode-preview-2026-12-12.apk` |
| Android application ID | `com.jmcstudyhub.jmc_app_v2.authenticated` |
| Version | `0.1.1` (2) |
| Size | 54,666,066 bytes |
| APK SHA-256 | `51FE9E55A0E6D9CA3D83A68D4C109F46C5D65F40058614FE23C88DB1EF9415C3` |
| Signature | APK Signature Scheme v2, verified with Android SDK `apksigner` |
| Signer certificate SHA-256 | `63FE3A5271C237F48B8557B2ED7B0FA9A1D69C6BEADEB06205AC0B15D1C3803E` |

The Enhanced Preview builds on accepted commit `97f758400a6de8f2e85c07cb1c3021c111b80ee0`. It adds live WordPress Articles with search, category filtering, pagination and cached offline reading. The shared renderer supports English and Hindi, structured tables, image zoom and reading-position retention. Navigation keeps authorized content available while it revalidates in the background.

Production uses Accounts `0.5.0-preview.4` and Courses `0.3.2-rich.1` at `https://jmcstudyhub.com/wp-json/jmc-mobile/v1`. Rich lessons are limited to the approved pilots and their eligible lessons. Each reopening checks access with the server. Protected lesson and image data stay in account-scoped memory. Public articles can be cached for offline reading. Lesson and course completion mutations remain disabled.

Flutter analysis reported no issues. All 452 tests passed in the consolidated regression suite. The catalogue client retains its established error message for oversized responses.

The Enhanced Preview is stored separately. The two previous signed APKs match their accepted SHA-256 hashes.

| Preserved APK | SHA-256 |
| --- | --- |
| `build/releases/production-user-mode-preview/jmc-user-mode-preview-production-2026-12-12.apk` | `C39B22E6047972D4398ABEFE489B6EC1798D96F1F0EF20EB1C12DD903F01B804` |
| `build/releases/connected-guest-mode/jmc-connected-guest-mode.apk` | `BD270161E1BC26CA6949ECE961A596D5C6BABB6E16A70106375FC57031CD8056` |

## Signed-release Android smoke test

The signed APK installed and launched without ADB reverse forwarding. The installed file matched the release SHA-256. Pilot 8994 signed in, opened course 173275 from My Learning, loaded an approved rich lesson with text and an inline image, and verified that the completion action was absent. A public article opened from Home. Logout returned Account to **Sign in**.

## Production Android acceptance before signing

Both pilots passed. Pilot 8993 saw course 178430 at 0/44, with English reading and tables. The sampled lessons supplied no images. Pilot 8994 saw course 173275 at 0/312, with Hindi and English reading, tables, authenticated images, full-screen zoom and pan, and scroll restoration. Account switching, logout, Articles search and filtering, pagination and cached offline reopening passed.

| Device measurement | Observed |
| --- | --- |
| Open rich lesson to visible text, including access verification | 3.9–5.0 s |
| Return to retained curriculum | 41–44 ms |
| Warm tab revisit to next rendered frame | 78–110 ms |
| Reopen the same article from memory | 32–35 ms |

These timings came from the production-connected Android pilot build. Lesson text appeared before images finished loading. Returning to the fresh curriculum sent no curriculum request. Merged table cells passed fixtures. The sampled production lessons supplied no merged cells.

## Build command

Use the existing JMC preview signing environment with credentials entered in the private local terminal.

```powershell
flutter build apk --release --no-pub --build-name 0.1.1 --build-number 2 --target lib/main_authenticated.dart "--dart-define=JMC_AUTH_API_BASE=https://jmcstudyhub.com/wp-json/jmc-mobile/v1" "--dart-define=JMC_APPROVED_AUTH_API_BASE=https://jmcstudyhub.com/wp-json/jmc-mobile/v1" "--dart-define=JMC_AUTH_DESIGNATED_PREVIEW=true" "--dart-define=JMC_AUTH_RICH_PILOT=true"
```
