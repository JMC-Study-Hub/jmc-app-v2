import java.net.URI
import java.util.Base64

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
val previewSigningTarget = remoteDemoTarget || authenticatedTarget
val dartDefines = providers.gradleProperty("dart-defines").orNull.orEmpty().split(',')
    .mapNotNull { runCatching { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }.getOrNull() }
val richPilotInstall = authenticatedTarget && "JMC_AUTH_PILOT_INSTALL=true" in dartDefines
val standaloneVideo = authenticatedTarget && "JMC_AUTH_STANDALONE_VIDEO=true" in dartDefines
val unsignedStakeholder = authenticatedTarget &&
    providers.gradleProperty("jmcUnsignedStakeholder").orNull == "true"

val signingNames = listOf(
    "JMC_DEMO_KEYSTORE", "JMC_DEMO_STORE_PASSWORD", "JMC_DEMO_KEY_ALIAS", "JMC_DEMO_KEY_PASSWORD"
)
val authenticatedSigningReady = signingNames.all {
    providers.environmentVariable(it).orNull?.isNotBlank() == true
}

fun demoSigningValue(name: String): String =
    providers.environmentVariable(name).orNull?.takeIf { it.isNotBlank() }
        ?: throw GradleException("The preview requires approved signing configuration ($name).")

if (authenticatedTarget) {
    val encodedDefines = providers.gradleProperty("dart-defines").orNull.orEmpty()
    val verifyPreview = tasks.register("verifyAuthenticatedPreviewRelease") {
        doLast {
            if (richPilotInstall) throw GradleException("The pilot install package is debug-only.")
            val definitions = encodedDefines.split(',').filter { it.isNotEmpty() }.mapNotNull {
                val parts = String(Base64.getDecoder().decode(it), Charsets.UTF_8).split('=', limit = 2)
                if (parts.size == 2) parts[0] to parts[1] else null
            }.groupBy({ it.first }, { it.second })
            val supplied = definitions["JMC_AUTH_API_BASE"]?.singleOrNull()
            val approved = definitions["JMC_APPROVED_AUTH_API_BASE"]?.singleOrNull()
            val designatedPreview = definitions["JMC_AUTH_DESIGNATED_PREVIEW"]?.singleOrNull() == "true"
            if (standaloneVideo && (!designatedPreview ||
                definitions["JMC_AUTH_STANDALONE_VIDEO"]?.singleOrNull() != "true" ||
                definitions["JMC_AUTH_RICH_PILOT"]?.singleOrNull() != "true")
            ) throw GradleException("Standalone video requires the authorized production rich-reading preview.")
            val base = supplied?.let { runCatching { URI(it) }.getOrNull() }
            val host = base?.host?.lowercase()
            if (base == null || host == null || supplied == null || approved == null ||
                supplied.removeSuffix("/") != approved.removeSuffix("/") ||
                base.scheme != "https" || base.userInfo != null ||
                base.rawQuery != null || base.rawFragment != null ||
                base.port !in -1..65535 || base.port == 0 ||
                base.rawPath.removeSuffix("/") != "/wp-json/jmc-mobile/v1" ||
                (if (designatedPreview) {
                    host != "jmcstudyhub.com" || base.port !in setOf(-1, 443)
                } else {
                    host in setOf("jmcstudyhub.com", "www.jmcstudyhub.com")
                }) ||
                !host.contains('.') ||
                !host.substringAfterLast('.').matches(Regex("[a-z][a-z0-9-]+")) ||
                host.substringAfterLast('.') in setOf(
                    "local", "localhost", "internal", "test", "invalid", "example", "onion"
                )
            ) {
                throw GradleException("The User Mode Preview release requires an explicitly authorized HTTPS API base.")
            }
            if (unsignedStakeholder && !designatedPreview) {
                throw GradleException("Unsigned stakeholder packaging requires designated preview.")
            }
            if (!unsignedStakeholder && !authenticatedSigningReady) {
                throw GradleException("The User Mode Preview release requires the JMC_DEMO signing configuration.")
            }
        }
    }
    tasks.matching { it.name == "preReleaseBuild" }.configureEach {
        dependsOn(verifyPreview)
    }
}

android {
    namespace = "com.jmcstudyhub.jmc_app_v2"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        manifestPlaceholders["jmcStandaloneVideo"] = "false"
        manifestPlaceholders["jmcLauncherName"] = if (localDevelopmentTarget)
            "@string/jmc_localwp_launcher_name" else "@string/jmc_launcher_name"
        manifestPlaceholders["jmcLauncherIcon"] = if (localDevelopmentTarget)
            "@mipmap/ic_launcher_localwp" else "@mipmap/ic_launcher"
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
        versionCode = if (unsignedStakeholder)
            providers.gradleProperty("flutter.versionCode").get().toInt()
        else flutter.versionCode
        versionName = if (unsignedStakeholder)
            providers.gradleProperty("flutter.versionName").get()
        else flutter.versionName
    }

    if (previewSigningTarget) {
        signingConfigs.create("remoteDemo") {
            if (!unsignedStakeholder && (remoteDemoTarget || authenticatedSigningReady)) {
                storeFile = file(demoSigningValue("JMC_DEMO_KEYSTORE"))
                storePassword = demoSigningValue("JMC_DEMO_STORE_PASSWORD")
                keyAlias = demoSigningValue("JMC_DEMO_KEY_ALIAS")
                keyPassword = demoSigningValue("JMC_DEMO_KEY_PASSWORD")
            }
        }
    }

    if (localDevelopmentTarget) {
        sourceSets.getByName("debug").res.srcDir("src/localwp/res")
    }

    buildTypes {
        debug {
            if (localDevelopmentTarget) applicationIdSuffix = ".local"
            if (richPilotInstall) applicationIdSuffix = ".richpilot"
        }
        release {
            manifestPlaceholders["jmcStandaloneVideo"] = standaloneVideo.toString()
            signingConfig = if (unsignedStakeholder) null else
                signingConfigs.getByName(if (previewSigningTarget) "remoteDemo" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.credentials:credentials:1.6.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.6.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.2.0")
}

flutter {
    source = "../.."
}
