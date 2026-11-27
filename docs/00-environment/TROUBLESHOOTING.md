# Troubleshooting log

| Symptom | Resolution / guidance |
|---|---|
| Flutter doctor cannot locate Android SDK | Install SDK through Android Studio and point Flutter at C:\Users\intel\Android; set ANDROID_HOME; verify licenses and doctor. |
| Visual Studio missing | Not needed for Android; disable Windows desktop target. |
| Emulator version unknown | Expected after emulator removal or absence; physical device workflow unaffected. |
| Missing .gitconfig | Initialize Git author identity; not a broken installation. |
| Not a git repository | Change from Projects parent directory into jmc-app-v2; do not git init again. |
| CRLF will be replaced by LF | Expected with core.autocrlf=input; commit succeeded. |
| Duplicate dart.flutterSdkPath / missing comma | Merge JSON settings, keep one SDK path. Formatter warning may require inspection; casing alone not a guaranteed fix. |
| flutter run -d android finds no matching device | Use exact ID from flutter devices, not generic android. |
| sdkmanager deprecation / Android CLI package not found | Automatic NDK installation failed; install NDK 28.2.13676358 through Android Studio SDK Tools > Show Package Details > NDK (Side by side). Subsequent APK compilation succeeded. Do not change Java/Gradle blindly. |
| INSTALL_FAILED_USER_RESTRICTED | Review phone USB installation permissions and accept install prompt. Subsequent deployment succeeded. Do not disable Play Protect or other security safeguards. |

Hot reload preserves state; hot restart resets state. Keep diagnostic project separate from application source. First build may download substantial dependencies. Monitor storage and avoid unnecessary tools.
