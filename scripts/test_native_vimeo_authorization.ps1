$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (!$env:JAVA_HOME -or !$env:GRADLE_USER_HOME -or !$env:ANDROID_HOME) {
    throw 'Set JAVA_HOME, GRADLE_USER_HOME and ANDROID_HOME to the existing Android toolchain.'
}
$java = Join-Path $env:JAVA_HOME 'bin/java.exe'
$cache = Join-Path $env:GRADLE_USER_HOME 'caches/modules-2/files-2.1'
$kotlinVersion = '2.4.20'
function Cached-Jar($relativePath) {
    $jar = Get-ChildItem -LiteralPath (Join-Path $cache $relativePath) -Recurse -Filter '*.jar' -File | Select-Object -First 1
    if (!$jar) { throw "Cached dependency missing: $relativePath" }
    return $jar.FullName
}
$stdlib = Cached-Jar "org.jetbrains.kotlin/kotlin-stdlib/$kotlinVersion"
$compiler = @(
    (Cached-Jar "org.jetbrains.kotlin/kotlin-compiler-embeddable/$kotlinVersion"),
    (Cached-Jar "org.jetbrains.kotlin/kotlin-build-tools-api/$kotlinVersion"),
    $stdlib,
    (Cached-Jar "org.jetbrains.kotlin/kotlin-script-runtime/$kotlinVersion"),
    (Cached-Jar 'org.jetbrains.kotlin/kotlin-reflect/1.6.10'),
    (Cached-Jar "org.jetbrains.kotlin/kotlin-daemon-embeddable/$kotlinVersion"),
    (Cached-Jar 'org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm/1.8.0'),
    (Cached-Jar 'org.jetbrains/annotations/13.0')
) -join ';'
$androidJar = Join-Path $env:ANDROID_HOME 'platforms/android-36/android.jar'
$embedding = Cached-Jar 'io.flutter/flutter_embedding_release'
$classes = Join-Path $root 'build/native-vimeo-tests/classes'
New-Item -ItemType Directory -Force -Path $classes | Out-Null
$native = Join-Path $root 'android/app/src/main/kotlin/com/jmcstudyhub/jmc_app_v2'
$sources = @(
    (Join-Path $native 'VimeoRedemption.kt'),
    (Join-Path $native 'SecureVimeoView.kt'),
    (Join-Path $native 'VimeoCaptionResource.kt'),
    (Join-Path $native 'VimeoMediaPreflight.kt'),
    (Join-Path $native 'SecureSessionStore.kt'),
    (Join-Path $root 'test/native_android/VimeoRedemptionTest.kt')
)
# Compile the real Android bridge against the installed SDK, then execute its
# pure JVM redemption policy. This task creates only test class files.
& $java '-Xmx768m' -cp $compiler org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -jvm-target 17 -classpath "$stdlib;$androidJar;$embedding" -d $classes @sources
if ($LASTEXITCODE -ne 0) { throw 'Native Kotlin test compilation failed.' }
& $java -cp "$classes;$stdlib" com.jmcstudyhub.jmc_app_v2.VimeoRedemptionTestKt
if ($LASTEXITCODE -ne 0) { throw 'Native Vimeo authorization regression failed.' }
