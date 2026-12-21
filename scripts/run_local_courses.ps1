param(
    [string]$DeviceId = 'NNE6MF75PV75GIUO',
    [ValidateSet('Courses', 'Accounts', 'Integration', 'Unified')]
    [string]$Mode = 'Courses',
    [switch]$EnableCompletion,
    [switch]$EnableStageARead,
    [switch]$EnableRichReading,
    [switch]$EnableVideo,
    [switch]$EnableQuizAttempts,
    [switch]$EnableQuizReview,
    [switch]$EnableFullCurriculum,
    [switch]$EnableCatalogueFilters,
    [switch]$EnableMockTests,
    [switch]$EnableMockTestWrites,
    [string]$ReadinessServiceInfo,
    [switch]$EnableGoogle,
    [string]$GoogleVerificationEmail,
    [switch]$BuildOnly,
    [switch]$KeepReverse
)

$ErrorActionPreference = 'Stop'
if ($EnableStageARead -and ($Mode -ne 'Unified' -or $EnableCompletion -or $EnableRichReading -or
    $EnableVideo -or $EnableQuizAttempts -or $EnableQuizReview -or $EnableFullCurriculum -or
    $EnableCatalogueFilters -or $EnableMockTests -or $EnableMockTestWrites -or $EnableGoogle -or
    $ReadinessServiceInfo)) {
    throw 'Stage A requires Unified mode with other acceptance options disabled.'
}
if ($EnableCompletion -and $Mode -notin @('Integration', 'Unified')) {
    throw 'Completion is available only in controlled Integration or Unified mode.'
}
if ($EnableRichReading -and $Mode -ne 'Unified') {
    throw 'Rich reading is available only in controlled Unified mode.'
}
if ($EnableVideo -and $Mode -ne 'Unified') {
    throw 'Video is available only in controlled Unified mode.'
}
if ($EnableQuizAttempts -and ($Mode -ne 'Unified' -or $EnableCompletion)) {
    throw 'Quiz attempts require controlled Unified mode with completion writes disabled.'
}
if ($EnableQuizReview -and ($Mode -ne 'Unified' -or $EnableCompletion -or $EnableMockTestWrites)) {
    throw 'Quiz review requires controlled Unified mode without completion or mock test writes.'
}
if ($EnableFullCurriculum -and $Mode -ne 'Unified') {
    throw 'Full curriculum is available only in controlled Unified mode.'
}
if ($EnableCatalogueFilters -and $Mode -ne 'Unified') {
    throw 'Server catalogue filtering is available only in controlled Unified mode.'
}
if ($EnableMockTests -and ($Mode -ne 'Unified' -or $EnableCompletion)) {
    throw 'Mock tests require controlled Unified mode with completion writes disabled.'
}
if ($EnableMockTestWrites -and (!$EnableMockTests -or $EnableQuizAttempts -or $EnableVideo)) {
    throw 'Writable mock tests require Unified MTP without quiz attempt or video options.'
}
if ($ReadinessServiceInfo -and $Mode -ne 'Unified') {
    throw 'The read-only readiness diagnostic requires controlled Unified mode.'
}
if ($EnableGoogle -and ($Mode -ne 'Unified' -or $EnableCompletion -or $EnableVideo -or $EnableQuizAttempts -or $EnableMockTestWrites -or $ReadinessServiceInfo)) {
    throw 'Google acceptance requires Unified without completion, video, quiz attempts, mock writes or readiness probes.'
}
if ($BuildOnly -and !$EnableStageARead -and !$EnableGoogle -and !$EnableMockTests -and !($EnableQuizReview -and $EnableFullCurriculum -and $EnableCatalogueFilters)) {
    throw 'BuildOnly requires a Unified Google, mock test or consolidated core acceptance configuration.'
}
$project = Split-Path -Parent $PSScriptRoot
$certificatePath = Join-Path $env:APPDATA 'Local\run\router\nginx\certs\jmc-dev.local.crt'
$assetPath = Join-Path $project 'android\app\src\debug\assets\flutter_assets\jmc-dev-local-public.der'
$certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($certificatePath)
$trusted = Get-ChildItem Cert:\CurrentUser\Root, Cert:\LocalMachine\Root | Where-Object Thumbprint -eq $certificate.Thumbprint
if ($certificate.HasPrivateKey -or -not $trusted) {
    throw 'The LocalWP certificate file must be public and already trusted on Windows.'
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

    if (-not $BuildOnly -or $KeepReverse) {
        $existing = adb -s $DeviceId reverse --list
        if ($LASTEXITCODE -ne 0) { throw 'Could not query the selected ADB device.' }
        $mapping = $existing | Where-Object { $_ -match '\s+tcp:443\s+' }
        if ($mapping -and $mapping -notmatch '\s+tcp:443\s+tcp:443\s*$') {
            throw 'The selected device already uses reverse port 443 for a different target.'
        }
        if (-not $mapping) {
            adb -s $DeviceId reverse --no-rebind tcp:443 tcp:443
            if ($LASTEXITCODE -ne 0) { throw 'Could not create the ADB reverse connection.' }
            $addedReverse = $true
        }

        if ($KeepReverse) {
            Write-Host "USB reverse will stay active for cold launches. After testing, run: adb -s $DeviceId reverse --remove tcp:443"
        }
    }

    $localCheck = $Mode.ToLowerInvariant()
    $completion = $EnableCompletion.IsPresent.ToString().ToLowerInvariant()
    $richReading = $EnableRichReading.IsPresent.ToString().ToLowerInvariant()
    $video = $EnableVideo.IsPresent.ToString().ToLowerInvariant()
    $quiz = $EnableQuizAttempts.IsPresent.ToString().ToLowerInvariant()
    $quizReview = $EnableQuizReview.IsPresent.ToString().ToLowerInvariant()
    $fullCurriculum = $EnableFullCurriculum.IsPresent.ToString().ToLowerInvariant()
    $catalogueFilters = $EnableCatalogueFilters.IsPresent.ToString().ToLowerInvariant()
    $mockTests = $EnableMockTests.IsPresent.ToString().ToLowerInvariant()
    $mockWrites = $EnableMockTestWrites.IsPresent.ToString().ToLowerInvariant()
    $googleOAuth = @()
    if ($Mode -eq 'Unified') {
        $googleOAuth += '--dart-define=JMC_LOCAL_GOOGLE_SERVER_CLIENT_ID=150905822943-n6erog6pcraphiklj281pq7m69hb2cit.apps.googleusercontent.com'
    }
    if ($EnableGoogle) { $googleOAuth += '--dart-define=JMC_LOCAL_GOOGLE_AUTH=true' }
    if ($EnableGoogle -and $GoogleVerificationEmail) {
        $googleOAuth += "--dart-define=JMC_LOCAL_GOOGLE_VERIFICATION_EMAIL=$GoogleVerificationEmail"
    }
    $diagnostic = @()
    if ($ReadinessServiceInfo) {
        $diagnostic += "--vmservice-out-file=$ReadinessServiceInfo"
        $diagnostic += '--dart-define=JMC_LOCAL_PROGRESS_READINESS=true'
    }
    $localArgs = @(
        '--debug', '--no-pub', '-t', 'lib/main_local_courses.dart',
        "--dart-define=JMC_LOCAL_CHECK=$localCheck",
        "--dart-define=JMC_LOCAL_COMPLETION=$completion",
        "--dart-define=JMC_LOCAL_RICH_READING=$richReading",
        "--dart-define=JMC_LOCAL_VIDEO=$video",
        "--dart-define=JMC_LOCAL_QUIZ_ATTEMPTS=$quiz",
        "--dart-define=JMC_LOCAL_QUIZ_REVIEW=$quizReview",
        "--dart-define=JMC_LOCAL_FULL_CURRICULUM=$fullCurriculum",
        "--dart-define=JMC_LOCAL_CATALOGUE_FILTERS=$catalogueFilters",
        "--dart-define=JMC_LOCAL_MOCK_TESTS=$mockTests",
        "--dart-define=JMC_LOCAL_MOCK_TEST_WRITES=$mockWrites"
    )
    if ($EnableStageARead) { $localArgs += '--dart-define=JMC_AUTH_STAGE_A_READ=true' }
    if ($BuildOnly) {
        flutter --no-version-check build apk @localArgs @googleOAuth
        if ($LASTEXITCODE -ne 0) { throw 'Flutter could not build the controlled LocalWP APK.' }
    } else {
        flutter run -d $DeviceId @localArgs @googleOAuth @diagnostic
        if ($LASTEXITCODE -ne 0) { throw 'Flutter could not launch controlled local mode.' }
    }
} finally {
    if ($addedReverse -and -not $KeepReverse) {
        adb -s $DeviceId reverse --remove tcp:443
    }
    if ($staged) { Remove-Item -LiteralPath $assetPath }
    Pop-Location
}
