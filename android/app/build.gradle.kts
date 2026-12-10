plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val flutterTarget = providers.gradleProperty("target").orNull?.replace('\\', '/')
val remoteDemoTarget = flutterTarget == "lib/main_remote_demo.dart" ||
    flutterTarget?.endsWith("/lib/main_remote_demo.dart") == true
val localDevelopmentTarget = flutterTarget == "lib/main_local_courses.dart" ||
    flutterTarget?.endsWith("/lib/main_local_courses.dart") == true
val authenticatedTarget = flutterTarget == "lib/main_authenticated.dart" ||
    flutterTarget?.endsWith("/lib/main_authenticated.dart") == true

fun demoSigningValue(name: String): String =
    providers.environmentVariable(name).orNull?.takeIf { it.isNotBlank() }
        ?: throw GradleException("The remote demo requires approved signing configuration ($name).")

android {
    namespace = "com.jmcstudyhub.jmc_app_v2"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = if (authenticatedTarget) {
            "com.jmcstudyhub.jmc_app_v2.authenticated"
        } else {
            "com.jmcstudyhub.jmc_app_v2"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (remoteDemoTarget) {
        signingConfigs.create("remoteDemo") {
            storeFile = file(demoSigningValue("JMC_DEMO_KEYSTORE"))
            storePassword = demoSigningValue("JMC_DEMO_STORE_PASSWORD")
            keyAlias = demoSigningValue("JMC_DEMO_KEY_ALIAS")
            keyPassword = demoSigningValue("JMC_DEMO_KEY_PASSWORD")
        }
    }

    buildTypes {
        debug {
            if (localDevelopmentTarget) applicationIdSuffix = ".local"
        }
        release {
            signingConfig = signingConfigs.getByName(if (remoteDemoTarget) "remoteDemo" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
