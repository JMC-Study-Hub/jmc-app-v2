# JMC V2 — Development environment SOP
Document JMC-V2-ENV-001 | v1.0 | 27 November 2026

Status: Android debug development technically verified; documentation commit and administrative closeout pending.

## Reproduce on Windows
1. Install Git for Windows (with Credential Manager), VS Code, Flutter stable SDK and Android Studio from their official distribution sites. Use the recorded versions in TOOLCHAIN_VERSIONS.md where available; verify compatibility if substituting newer versions. Python is optional. Do not install standalone Dart, Gradle, an emulator or Visual Studio C++ workloads for this Android workflow.
2. Add Flutter's bin directory and Android SDK platform-tools to user PATH. In Android Studio SDK Manager install the recorded platform, build-tools, command-line tools, platform-tools and exact NDK. Retain Android Studio's bundled JDK. Do not select preview packages unnecessarily.
3. Set user environment variables using PowerShell (adjust paths for another machine):

```powershell
$root = 'D:\Development'
'Projects','Sandbox','Caches\Gradle','Caches\Pub','Documentation','Tools' | ForEach-Object { New-Item -ItemType Directory -Force -Path (Join-Path $root $_) | Out-Null }
[Environment]::SetEnvironmentVariable('GRADLE_USER_HOME', "$root\Caches\Gradle", 'User')
[Environment]::SetEnvironmentVariable('PUB_CACHE', "$root\Caches\Pub", 'User')
[Environment]::SetEnvironmentVariable('ANDROID_HOME', 'C:\Users\intel\Android', 'User')
```

Restart terminal and VS Code; then run:

```powershell
flutter config --android-sdk "$env:ANDROID_HOME"
flutter config --no-enable-windows-desktop
flutter doctor --android-licenses
flutter doctor -v
adb version
code --install-extension dart-code.flutter
```

Review licenses before acceptance. Dart extension is a dependency of the Flutter extension. The recorded configuration uses Android Studio's JDK automatically; no separate JAVA_HOME was required.

4. VS Code user settings: set `dart.flutterSdkPath` to `C:\Users\intel\flutter` (escape backslashes in JSON), enable Dart format on save, set formatter to `dart-code.dart-code`, indentation 2 and ruler 80. Merge settings, do not overwrite unrelated preferences. Formatter warning resolution and actual format-on-save remain unverified.
5. Set Git identity with your own author name and GitHub verified or noreply email. Recommended global defaults: init.defaultBranch=main, core.editor=code --wait, core.longpaths=true, core.autocrlf=input, push.default=simple, pull.ff=only, fetch.prune=true. Use HTTPS with Credential Manager; never store secrets in the repository.
6. Clone the existing private repository, do not reinitialize it:

```powershell
cd D:\Development\Projects
git clone https://github.com/JMC-Study-Hub/jmc-app-v2.git
cd jmc-app-v2
git status
git remote -v
```

7. POCO M7: Settings > About phone > tap OS version seven times; Additional settings > Developer options > USB debugging and Install via USB. Connect data cable, accept trusted PC authorization and installation prompt. Verify `adb devices -l` and `flutter devices`. Disable debugging when not needed.
8. Postman Web: sign in, use Cloud Agent for public test, GET https://postman-echo.com/get. Keep JMC requests and credentials private; production authentication is not verified.
9. Codex in VS Code: sign in, open repository and request read-only inventory and document summary. Keep sandbox and approvals. Editing/command execution not independently verified.
10. Run isolated diagnostic (not inside production repository):

```powershell
cd D:\Development\Sandbox
flutter create --platforms=android flutter_diagnostics
cd flutter_diagnostics
flutter analyze
flutter test
flutter devices
flutter run -d YOUR_DEVICE_ID
```

Replace YOUR_DEVICE_ID with actual ID. Tap counter, press r (counter retained), q to terminate. If NDK install fails, use SDK Manager as described in TROUBLESHOOTING.md. Check actual cache growth on D: and free space on C: as builds accumulate.

## Acceptance evidence
Flutter doctor Android section passed; APK debug compilation and installation succeeded; phone displayed counter 8; user confirmed r preserved counter and q worked. Analysis: no issues (37.3 s); widget test: 1/1 passed. Git push and pull succeeded; commit d82e9b8 verified. Postman 200 OK, 1/1 test passed. Codex read-only inventory matched repository.

Not covered: release signing/build, iOS compilation, production APIs, Codex write operations, GitHub issue automation runtime test, exact cache usage, IDE breakpoint/format-on-save. These are deferred, not claimed as passed.
