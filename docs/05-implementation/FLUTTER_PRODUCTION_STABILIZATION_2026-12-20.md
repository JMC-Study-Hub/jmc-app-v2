# Flutter production stabilization

The cumulative handoff is Flutter **0.1.11 (Build 12)** with production Accounts **0.5.1-prod.3** and Courses **0.3.2-video.3**.

| Build | Change |
| --- | --- |
| 6 | Enabled capability-gated Google sign-in and existing-account linking. |
| 7 | Corrected the empty My Learning state, startup transition and course access messaging. |
| 8 | Stabilized session restoration, refresh coordination and learner navigation. |
| 9 | Restored immediate Login access and revised Login layout and foreground recovery. |
| 10 | Distinguished temporary verification from expiry, refined Login and reused fresh enrolment listings during required recovery. |
| 11 | Separated app lifecycle from authorization and Vimeo playback. Ordinary switching retains valid sessions, lesson state and functional players. |
| 12 | Added one automatic renderer recovery attempt per manual playback start, using a fresh authorized single-use grant and seeking to the last known position when supported. Retry remains available after a recoverable failure. |

Production supports conventional and Google sign-in, eligible account linking, capability-gated profile and password operations, and website registration and reset. Course access remains entitlement-gated. Native registration, native quiz and completion writes, Mock Test PRO and commerce remain off in production. Academic, native quiz and Mock Test PRO implementations in this backup are LocalWP integration source.

Build 11 passed 9 of 10 physical acceptance checks. Build 12 passed nine targeted automated tests, Dart analysis and PowerShell syntax validation. Build 12 device diagnostics show normal switching retains authorization and resumes the player. Renderer-loss recovery and position restoration on a physical device, plus confirmation after real access-token expiry, remain outstanding.

Latest signed APK: `jmc-stakeholder-0.1.11-12-signed.apk`. SHA-256: `D106D338A31B50394848D6540615F155D795B4C2DABF3A08D4FB35C609A4F91F`. Store signed artifacts and device diagnostics outside Git. Release scripts accept local `JAVA_HOME`, `ANDROID_HOME` or `ANDROID_SDK_ROOT`, and an approved local keystore path via `JMC_DEMO_KEYSTORE` or the existing local signing record. Use the private signing prompt.

The immediate Academic priority is to carry the accepted LocalWP integration forward and validate native curriculum, content-drip and quiz review with approved isolated fixtures before proposing production activation or writes.
