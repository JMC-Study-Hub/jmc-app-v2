# Flutter cold-start defect

19 December 2026 · Stakeholder Build 4 · Android 16 on the designated POCO M7 Pro 5G

## Cause and correction

Build 4 retained Android’s native starting window at 2.120, 6.080, 11.142 and 21.140 seconds after a force-stop launch. Bringing the task back to the foreground took 111 ms according to `am start -W`. The controlled launch showed the same native splash Rahul reported. [ADB baseline](../../build/cold-start-p0/before-build4.txt)

`ApplicationStartup` deferred Flutter’s first frame on Android. After the logo was decoded, its post-frame callback called `allowFirstFrame()` and waited for `waitUntilFirstFrameRasterized`. The Flutter scheduler skips the warm-up frame requested by `allowFirstFrame()` while it is running post-frame callbacks. When no frame was otherwise scheduled, the code waited for a rasterized frame without requesting one. A foreground transition could provide the missing frame. The Android startup regression failed on the original code because the first frame was withheld.

`lib/main.dart` now advances from branded loading to the initialized view or recovery as soon as initialization completes. `lib/shared/branded_startup.dart` renders branding without controlling frame delivery. The authenticated entry point retains its original startup sequence. It loads the local catalogue before constructing Home, refreshes the remote catalogue in the background, and verifies the saved session independently of Home rendering. The existing authorization checks still control protected routes and content.

## Automated verification

The Android startup regression passed after the correction. It verifies that Flutter can submit its branded frame during pending initialization and enter Home after initialization completes, independently of the logo decode. The final focused run passed 59 startup, conventional login, saved-session and catalogue tests. A preliminary sweep also passed the protected-content revocation and denial checks. One unchanged LocalWP curriculum-reuse test observed additional entitlement, curriculum and completion-status reads. Targeted Dart analysis and `git diff --check` passed.

## Physical verification

The device tests used production flags, ARM64 release AOT, the existing application identity and version, and the approved certificate. Installation was in place without clearing app data. The builds were temporary diagnostics. [Eight archived APK checksums](../../build/cold-start-p0/signed-archive-integrity.sha256)

The first diagnostic also moved local catalogue loading behind Home. It drew in 561–1,569 ms on five force-stop launches and reached Home each time, but did not reliably verify the saved pilot on cold launch. The archived Build 4 control restored the same saved pilot. The final patch therefore retains the original catalogue and session startup order and removes only the Flutter frame gate. [Initial launch measurements](../../build/cold-start-p0/after-launches.json) · [Archived session control](../../build/cold-start-p0/archived-auth-control.json) · [Initial diagnostic session control](../../build/cold-start-p0/diagnostic-auth-control.json)

The final diagnostic reached Home on five consecutive force-stop launches. Android first-draw times were 727, 596, 568, 603 and 585 ms. A tap on Courses completed 857 ms after a separate cold launch and selected the tab. Reopening the backgrounded task took 199 ms on the host. [Final launch measurements](../../build/cold-start-p0/narrow-launches.json) · [Early interaction](../../build/cold-start-p0/early-interaction.json) · [Installed hash](../../build/cold-start-p0/narrow-install.txt)

An approved pilot signed in conventionally during device testing. Initial saved-session checks on the mobile connection showed the existing verification-retry state, including on the narrower diagnostic. The request-level cause of that intermittent Accounts result was not isolated. With Android confirming no active network, first draw took 537 ms and public Home and My Learning were usable. My Learning offered sign-in and showed no protected actions. After restoring the original connection settings, Retry saved sign-in restored the existing session in the same process. A subsequent force-stop launch drew in 569 ms and restored the pilot without another credential entry. [Offline and recovery](../../build/cold-start-p0/offline-and-recovery.json) · [Authenticated cold launch](../../build/cold-start-p0/narrow-authenticated-after-recovery.json)

After a device reboot and unlock, the first launch drew in 2,231 ms, reached Home, and restored the signed-in Account. My Learning displayed the enrolled course’s View Curriculum action after restoration. The final diagnostic remains on the designated test phone. All eight archived signed APKs matched their pre-investigation hashes. [Post-reboot launch](../../build/cold-start-p0/after-reboot.json) · [My Learning after reboot](../../build/cold-start-p0/authenticated-learning-after-reboot.json)
