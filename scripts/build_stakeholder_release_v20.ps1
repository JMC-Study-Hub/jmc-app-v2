$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'JMC stakeholder 0.1.19 (20) private signing'
$root = Split-Path -Parent $PSScriptRoot
$destination = Join-Path $root 'build/stakeholder-0.1.19'
New-Item -ItemType Directory -Path $destination | Out-Null
$statusPath = Join-Path $destination 'status.json'
$output = Join-Path $destination 'jmc-stakeholder-0.1.19-20-signed.apk'
$phase = 'preflight'

function Write-Status($state, $detail = $null) {
    @{state=$state; detail=$detail} | ConvertTo-Json -Compress |
        Set-Content -LiteralPath $statusPath -Encoding UTF8
}

try {
    Set-Location -LiteralPath $root
    if (Test-Path -LiteralPath $output) { throw 'The Build 20 destination already exists.' }
    if (!$env:JAVA_HOME) { throw 'Set JAVA_HOME to the local Android JDK.' }
    if (!$env:JMC_DEMO_KEYSTORE) {
        $env:JMC_DEMO_KEYSTORE = (Get-Content 'build/task66-final/signing-status.json' -Raw | ConvertFrom-Json).details.keystore
    }
    $env:JMC_DEMO_KEY_ALIAS = 'jmc-demo'
    $keytool = Join-Path $env:JAVA_HOME 'bin/keytool.exe'
    $androidSdk = $env:ANDROID_HOME
    if (!$androidSdk) { $androidSdk = $env:ANDROID_SDK_ROOT }
    if (!$androidSdk) { throw 'Set ANDROID_HOME to the local Android SDK.' }
    $sdk = Join-Path $androidSdk 'build-tools/36.0.0'
    $certificate = '63FE3A5271C237F48B8557B2ED7B0FA9A1D69C6BEADEB06205AC0B15D1C3803E'
    $fingerprint = $certificate -replace '(..)(?!$)', '$1:'
    $phase = 'building'
    Write-Status $phase
    $base = 'https://jmcstudyhub.com/wp-json/jmc-mobile/v1'
    $definitions = @(
        "JMC_AUTH_API_BASE=$base",
        "JMC_APPROVED_AUTH_API_BASE=$base",
        'JMC_AUTH_DESIGNATED_PREVIEW=true',
        'JMC_AUTH_STAGE_A_READ=true',
        'JMC_AUTH_GENERAL_ACADEMIC=true',
        'JMC_AUTH_PRODUCTION_MTP=true',
        'JMC_AUTH_RICH_PILOT=true',
        'JMC_AUTH_PILOT_INSTALL=false',
        'JMC_AUTH_VIDEO_PILOT=false',
        'JMC_AUTH_STANDALONE_VIDEO=true',
        'JMC_AUTH_GOOGLE_SERVER_CLIENT_ID=150905822943-n6erog6pcraphiklj281pq7m69hb2cit.apps.googleusercontent.com'
    )
    @{
        entryPoint='lib/main_authenticated.dart'
        applicationId='com.jmcstudyhub.jmc_app_v2.authenticated'
        versionName='0.1.19'
        versionCode=20
        approvedCertificateSha256=$certificate
        dartDefines=$definitions
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $destination 'build-config.json') -Encoding UTF8
    $encoded = ($definitions | ForEach-Object {
        [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_))
    }) -join ','
    $localProperties = Join-Path $root 'android/local.properties'
    $original = [IO.File]::ReadAllBytes($localProperties)
    $properties = [regex]::Replace([IO.File]::ReadAllText($localProperties), '(?m)^flutter\.(?:buildMode|versionName|versionCode)=.*(?:\r?\n|$)', '')
    try {
        [IO.File]::WriteAllText($localProperties, $properties.TrimEnd() + "`r`nflutter.buildMode=release`r`nflutter.versionName=0.1.19`r`nflutter.versionCode=20`r`n")
        Push-Location (Join-Path $root 'android')
        try {
            $ErrorActionPreference = 'Continue'
            & .\gradlew.bat --offline --no-daemon --console=plain :app:assembleRelease '-PjmcUnsignedStakeholder=true' '-Pflutter.versionCode=20' '-Pflutter.versionName=0.1.19' '-Ptarget=lib/main_authenticated.dart' '-Ptarget-platform=android-arm,android-arm64,android-x64' '-Pbase-application-name=android.app.Application' '-Ptrack-widget-creation=false' "-Pdart-defines=$encoded" 2>&1 |
                Tee-Object -FilePath (Join-Path $destination 'gradle.log')
            $buildStatus = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            if ($buildStatus -ne 0) { throw "Release build failed with exit code $buildStatus." }
        } finally { Pop-Location }
    } finally { [IO.File]::WriteAllBytes($localProperties, $original) }
    $phase = 'awaiting_password'
    Write-Status $phase
    while ($true) {
        $secure = Read-Host -AsSecureString 'Enter the approved JMC demo keystore password (hidden)'
        try { $env:JMC_DEMO_STORE_PASSWORD = [System.Net.NetworkCredential]::new('', $secure).Password }
        finally { $secure.Dispose() }
        $ErrorActionPreference = 'Continue'
        $details = & $keytool -list -v -alias $env:JMC_DEMO_KEY_ALIAS -keystore $env:JMC_DEMO_KEYSTORE -storepass:env JMC_DEMO_STORE_PASSWORD 2>$null
        $keyStatus = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        if ($keyStatus -eq 0 -and ($details | Select-String -SimpleMatch $fingerprint)) { break }
        Remove-Item Env:JMC_DEMO_STORE_PASSWORD -ErrorAction SilentlyContinue
        Write-Host 'The approved certificate could not be verified. Try again.'
    }
    $env:JMC_DEMO_KEY_PASSWORD = $env:JMC_DEMO_STORE_PASSWORD
    $phase = 'signing'
    Write-Status $phase
    $unsigned = Join-Path $root 'build/app/outputs/apk/release/app-release-unsigned.apk'
    $source = Join-Path $destination 'build-20.pending'
    $signer = Join-Path $sdk 'apksigner.bat'
    $ErrorActionPreference = 'Continue'
    & $signer sign --ks $env:JMC_DEMO_KEYSTORE --ks-key-alias $env:JMC_DEMO_KEY_ALIAS --ks-pass env:JMC_DEMO_STORE_PASSWORD --key-pass env:JMC_DEMO_KEY_PASSWORD --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled true --v4-signing-enabled false --out $source $unsigned
    $signStatus = $LASTEXITCODE
    Remove-Item Env:JMC_DEMO_STORE_PASSWORD, Env:JMC_DEMO_KEY_PASSWORD -ErrorAction SilentlyContinue
    if ($signStatus -ne 0) { throw 'APK signing failed.' }

    $phase = 'verifying'
    Write-Status $phase
    $signature = & $signer verify --verbose --print-certs $source
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 0 -or !($signature -match '^Verified using v2 scheme.*: true$') -or !($signature -match '^Verified using v3 scheme.*: true$') -or !($signature -match "^Signer #1 certificate SHA-256 digest: $certificate$")) {
        throw 'The release APK signature or approved signing certificate failed verification.'
    }
    & (Join-Path $sdk 'zipalign.exe') -c -P 16 4 $source
    if ($LASTEXITCODE -ne 0) { throw 'The release APK failed 16 KiB ZIP alignment verification.' }
    $badging = & (Join-Path $sdk 'aapt.exe') dump badging $source
    if ($LASTEXITCODE -ne 0 -or !($badging -match "^package: name='com\.jmcstudyhub\.jmc_app_v2\.authenticated' versionCode='20' versionName='0\.1\.19'") -or ($badging -match '^application-debuggable')) {
        throw 'The release APK package, version or debug flag failed verification.'
    }
    $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    [IO.File]::Move($source, $output)
    if ((Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash -ne $hash) { throw 'The copied APK did not match the verified release.' }
    "$hash  $([IO.Path]::GetFileName($output))" | Set-Content -LiteralPath (Join-Path $destination 'SIGNED.sha256') -Encoding ascii
    Write-Status 'complete' @{sha256=$hash; certificateSha256=$certificate; package='com.jmcstudyhub.jmc_app_v2.authenticated'; version='0.1.19 (20)'}
    Write-Host 'Stakeholder Build 20 is signed and verified.'
} catch {
    Write-Status 'failed' @{phase=$phase; reason=$_.Exception.Message}
    throw
} finally {
    Remove-Item Env:JMC_DEMO_STORE_PASSWORD, Env:JMC_DEMO_KEY_PASSWORD -ErrorAction SilentlyContinue
}
