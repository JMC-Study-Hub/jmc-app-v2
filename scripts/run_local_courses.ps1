param(
    [string]$DeviceId = 'NNE6MF75PV75GIUO',
    [ValidateSet('Courses', 'Accounts', 'Integration', 'Unified')]
    [string]$Mode = 'Courses',
    [switch]$EnableCompletion,
    [switch]$EnableRichReading,
    [switch]$EnableVideo,
    [string]$ReadinessServiceInfo,
    [switch]$KeepReverse
)

$ErrorActionPreference = 'Stop'
if ($EnableCompletion -and $Mode -notin @('Integration', 'Unified')) {
    throw 'Completion is available only in controlled Integration or Unified mode.'
}
if ($EnableRichReading -and $Mode -ne 'Unified') {
    throw 'Rich reading is available only in controlled Unified mode.'
}
if ($EnableVideo -and $Mode -ne 'Unified') {
    throw 'Video is available only in controlled Unified mode.'
}
if ($ReadinessServiceInfo -and $Mode -ne 'Unified') {
    throw 'The read-only readiness diagnostic requires controlled Unified mode.'
}
$project = Split-Path -Parent $PSScriptRoot
$certificatePath = Join-Path $env:APPDATA 'Local\run\router\nginx\certs\jmc-dev.local.crt'
$assetPath = Join-Path $project 'android\app\src\debug\assets\flutter_assets\jmc-dev-local-public.der'
$certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($certificatePath)
$trusted = Get-ChildItem Cert:\CurrentUser\Root, Cert:\LocalMachine\Root | Where-Object Thumbprint -eq $certificate.Thumbprint
if ($certificate.HasPrivateKey -or -not $trusted) {
    throw 'The LocalWP certificate file must be public and already trusted on Windows.'
}

$existing = adb -s $DeviceId reverse --list
if ($LASTEXITCODE -ne 0) { throw 'Could not query the selected ADB device.' }
$mapping = $existing | Where-Object { $_ -match '\s+tcp:443\s+' }
if ($mapping -and $mapping -notmatch '\s+tcp:443\s+tcp:443\s*$') {
    throw 'The selected device already uses reverse port 443 for a different target.'
}

$staged = $false
$addedReverse = $false
Push-Location -LiteralPath $project
try {
    New-Item -ItemType Directory -Force (Split-Path -Parent $assetPath) | Out-Null
    $asset = [System.IO.File]::Open($assetPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
    $staged = $true
    try {
        $bytes = $certificate.RawData
        $asset.Write($bytes, 0, $bytes.Length)
    } finally {
        $asset.Dispose()
    }

    if (-not $mapping) {
        adb -s $DeviceId reverse --no-rebind tcp:443 tcp:443
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the ADB reverse connection.' }
        $addedReverse = $true
    }

    if ($KeepReverse) {
        Write-Host "USB reverse will stay active for cold launches. After testing, run: adb -s $DeviceId reverse --remove tcp:443"
    }

    $localCheck = $Mode.ToLowerInvariant()
    $completion = $EnableCompletion.IsPresent.ToString().ToLowerInvariant()
    $richReading = $EnableRichReading.IsPresent.ToString().ToLowerInvariant()
    $video = $EnableVideo.IsPresent.ToString().ToLowerInvariant()
    $diagnostic = @()
    if ($ReadinessServiceInfo) {
        $diagnostic += "--vmservice-out-file=$ReadinessServiceInfo"
        $diagnostic += '--dart-define=JMC_LOCAL_PROGRESS_READINESS=true'
    }
    flutter run --debug --no-pub -d $DeviceId -t lib/main_local_courses.dart "--dart-define=JMC_LOCAL_CHECK=$localCheck" "--dart-define=JMC_LOCAL_COMPLETION=$completion" "--dart-define=JMC_LOCAL_RICH_READING=$richReading" "--dart-define=JMC_LOCAL_VIDEO=$video" @diagnostic
    if ($LASTEXITCODE -ne 0) { throw 'Flutter could not launch controlled local mode.' }
} finally {
    if ($addedReverse -and -not $KeepReverse) {
        adb -s $DeviceId reverse --remove tcp:443
    }
    if ($staged) { Remove-Item -LiteralPath $assetPath }
    Pop-Location
}
