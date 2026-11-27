# JMC APP DEVELOPMENT — V2

## Development Environment Setup

**Document ID:** JMC-V2-ENV-001  
**Version:** 0.1.0  
**Date:** 27 November 2026  
**Status:** In Progress

## 1. Development Machine

- Operating System: Windows 11 25H2
- Processor: Intel Core i7-10510U
- CPU Cores: 4
- RAM: 8 GB
- Development Drive: D:
- Primary IDE: Visual Studio Code
- Testing Strategy: Physical Android device
- Target Platform: Android first, with iOS compatibility

## 2. Verified Toolchain

| Tool | Version |
|---|---|
| Git | 2.56.1.windows.1 |
| Git Credential Manager | 2.9.1 |
| Flutter | 3.50.1 Stable |
| Dart | 3.14.0 |
| DevTools | 2.61.0 |
| Python | 3.15.2 |
| VS Code | 1.148.0 |
| Android Platform | API 37.0 |
| Android Build-Tools | 36.0.0 |
| Android Platform-Tools | 37.0.3 |
| Java OpenJDK | 25.0.4.1 |
| Flutter VS Code Extension | 3.146.0 |
| Dart VS Code Extension | 3.146.0 |

## 3. Environment Configuration

- Flutter SDK: Existing installation on C:
- Android SDK: Existing installation on C:
- Android Studio: D:\Android Studio
- Development Workspace: D:\Development
- Gradle Cache: D:\Development\Caches\Gradle
- Dart Pub Cache: D:\Development\Caches\Pub

## 4. Engineering Decisions

- Functionality-first development.
- API-contract-driven implementation.
- Physical Android device testing instead of an emulator.
- VS Code as the primary development environment.
- Android Studio retained for Android SDK management.
- GitHub for version control and engineering documentation.
- GitHub Projects for roadmap and milestone tracking.
- Preserve the previous Flutter prototype as a historical reference.
- Reuse previously approved UI designs.
- No application feature development during Phase 0.

## 5. Verification Status

- [x] Existing software installation audit
- [x] Flutter SDK configuration
- [x] Android SDK configuration
- [x] Android SDK license acceptance
- [x] ADB executable verification
- [x] Environment variable configuration
- [x] VS Code integration
- [x] Git installation
- [x] GitHub repository creation
- [x] Local repository cloning
- [ ] Git push and pull verification
- [ ] GitHub Projects configuration
- [ ] Physical Android device testing
- [ ] Postman configuration
- [ ] Codex configuration
- [ ] Java and Gradle build compatibility
- [ ] Diagnostic Flutter application build
- [ ] Automated test verification
- [ ] Phase 0 final acceptance

## 6. Repository

Organization: JMC-Study-Hub

Repository: jmc-app-v2

Default Branch: main

## 7. Pending Work

Complete development environment verification before initiating application implementation.