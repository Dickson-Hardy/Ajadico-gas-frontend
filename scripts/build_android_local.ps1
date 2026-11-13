# Local Android rebuild. Does not install SDK packages or accept SDK licences.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$FlutterSdkPath,
    [Parameter(Mandatory=$true)][string]$AndroidSdkPath,
    [ValidateSet('Debug','Release')][string]$Mode = 'Release',
    [string]$InitScriptPath,
    [switch]$Offline,
    [switch]$CheckOnly
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$flutterCommand = Join-Path $FlutterSdkPath 'bin/flutter.bat'
$settings = @{}
# Read only explicitly permitted public values; never dot-source .env.
$permitted = @('SUPABASE_URL','SUPABASE_ANON_KEY','NEXT_PUBLIC_SUPABASE_URL','NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY')
$environmentFile = Join-Path $projectRoot '.env'
if (Test-Path -LiteralPath $environmentFile) {
    foreach ($line in Get-Content -LiteralPath $environmentFile) {
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$' -and $matches[1] -in $permitted) {
            $settings[$matches[1]] = $matches[2].Trim().Trim('"').Trim("'")
        }
    }
}
foreach ($name in $permitted) {
    $value = [Environment]::GetEnvironmentVariable($name)
    if (-not [string]::IsNullOrWhiteSpace($value)) { $settings[$name] = $value.Trim() }
}
$endpoint = $settings['SUPABASE_URL']
if (-not $endpoint) { $endpoint = $settings['NEXT_PUBLIC_SUPABASE_URL'] }
$publicKey = $settings['SUPABASE_ANON_KEY']
if (-not $publicKey) { $publicKey = $settings['NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY'] }
$uri = $null
if (-not [Uri]::TryCreate($endpoint,[UriKind]::Absolute,[ref]$uri) -or
    $uri.Scheme -ne 'https' -or $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
    throw 'A valid HTTPS public backend URL is required.'
}
# Intentionally pin this local live-backend build to the approved project.
if ($uri.Host -ne 'haeakygzrnrjwphmhlkp.supabase.co') { throw 'Unexpected backend project; review configuration.' }
$publicKeyValid = $publicKey -and $publicKey.StartsWith('sb_publishable_') -and $publicKey.Length -gt 20
if (-not $publicKeyValid -and $publicKey) {
    try {
        $parts = $publicKey.Split('.')
        if ($parts.Count -eq 3) {
            $payload = $parts[1].Replace('-','+').Replace('_','/')
            $payload = $payload.PadRight($payload.Length + ((4-$payload.Length%4)%4),'=')
            $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json
            $publicKeyValid = $claims.role -eq 'anon'
        }
    } catch { $publicKeyValid = $false }
}
if (-not $publicKeyValid) { throw 'Only a publishable/anon key may enter an APK; server keys are prohibited.' }
$signingReady = @('ANDROID_KEYSTORE_PATH','ANDROID_KEYSTORE_PASSWORD','ANDROID_KEY_ALIAS','ANDROID_KEY_PASSWORD' |
    Where-Object { [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($_)) }).Count -eq 0
$status = [pscustomobject]@{
    Mode = $Mode
    BackendHost = $uri.Host
    PublicKeyValidated = $true
    FlutterPresent = (Test-Path -LiteralPath $flutterCommand)
    AndroidPlatform35 = (Test-Path -LiteralPath (Join-Path $AndroidSdkPath 'platforms/android-35/android.jar'))
    AndroidPlatform36 = (Test-Path -LiteralPath (Join-Path $AndroidSdkPath 'platforms/android-36/android.jar'))
    AndroidBuildTools = (Test-Path -LiteralPath (Join-Path $AndroidSdkPath 'build-tools'))
    NativeToolchain = (Test-Path -LiteralPath (Join-Path $AndroidSdkPath 'ndk/28.2.13676358/source.properties'))
    LicencesPresent = (Test-Path -LiteralPath (Join-Path $AndroidSdkPath 'licenses/android-sdk-license'))
    ReleaseSigningConfigured = $signingReady
    Offline = [bool]$Offline
}
$status | Format-List
if ($CheckOnly) { return }
if (-not $status.FlutterPresent -or -not $status.AndroidPlatform35 -or -not $status.AndroidPlatform36 -or -not $status.AndroidBuildTools -or -not $status.NativeToolchain -or -not $status.LicencesPresent) {
    throw 'Android SDK setup/licence review is incomplete. No build was started.'
}
if ($Mode -eq 'Release' -and -not $signingReady) { throw 'Existing production release-signing settings are required. No debug fallback.' }
$previousAndroidHome = $env:ANDROID_HOME
$previousAndroidRoot = $env:ANDROID_SDK_ROOT
$startedAt = Get-Date
Push-Location $projectRoot
try {
    $env:ANDROID_HOME = $AndroidSdkPath
    $env:ANDROID_SDK_ROOT = $AndroidSdkPath
    & $flutterCommand pub get --offline
    if ($LASTEXITCODE -ne 0) { throw 'Cached Dart dependencies are incomplete. No APK built.' }
    $defines = @("SUPABASE_URL=$endpoint","SUPABASE_ANON_KEY=$publicKey")
    if ($Offline) {
        $properties = Get-Content -LiteralPath 'android/local.properties' -Raw
        foreach ($entry in @(@('sdk.dir',$AndroidSdkPath),@('flutter.sdk',$FlutterSdkPath))) {
            $normalized = $entry[1].Replace('\','/').TrimEnd('/')
            $stored = [regex]::Match($properties,'(?m)^'+[regex]::Escape($entry[0])+'=(.*)$').Groups[1].Value.Trim()
            $stored = $stored.Replace('\\','\').Replace('\:',':').Replace('\','/').TrimEnd('/')
            if ($stored -ne $normalized) {
                throw 'Offline build requires matching SDK paths in android/local.properties.'
            }
        }
        $encoded = ($defines | ForEach-Object { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_)) }) -join ','
        Push-Location android
        try {
            $gradleArguments = @('--offline','--console=plain','--max-workers=2','-Dorg.gradle.jvmargs=-Xmx2g -XX:MaxMetaspaceSize=768m','-Pkotlin.compiler.execution.strategy=in-process',":app:assemble$Mode",'-Ptarget=lib/main.dart','-Ptarget-platform=android-arm,android-arm64,android-x64',"-Pdart-defines=$encoded")
            if ($InitScriptPath) {
                $gradleArguments = @('--init-script',(Resolve-Path -LiteralPath $InitScriptPath).Path) + $gradleArguments
            }
            & ./gradlew.bat @gradleArguments
            if ($LASTEXITCODE -ne 0) { throw 'Offline Gradle build failed; no successful artifact is claimed.' }
        } finally { Pop-Location }
    } else {
        & $flutterCommand build apk ("--"+$Mode.ToLowerInvariant()) --no-pub "--dart-define=$($defines[0])" "--dart-define=$($defines[1])"
        if ($LASTEXITCODE -ne 0) { throw 'APK build failed; no successful artifact is claimed.' }
    }
    $apk = Join-Path $projectRoot ("build/app/outputs/flutter-apk/app-"+$Mode.ToLowerInvariant()+'.apk')
    if (-not (Test-Path -LiteralPath $apk) -or (Get-Item -LiteralPath $apk).LastWriteTime -lt $startedAt.AddSeconds(-2)) {
        throw 'No fresh APK found. Historical artifacts are not a new build.'
    }
    $tools = Get-ChildItem -LiteralPath (Join-Path $AndroidSdkPath 'build-tools') -Directory |
        Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
    & (Join-Path $tools.FullName 'apksigner.bat') verify --print-certs $apk
    if ($LASTEXITCODE -ne 0) { throw 'APK signature verification failed.' }
    $label = if ($Mode -eq 'Debug') { 'local-test-debug-live-backend' } else { 'release-live-backend' }
    $destination = Join-Path $projectRoot ("Ajadico-$label-"+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.apk')
    if (Test-Path -LiteralPath $destination) { throw 'Artifact target exists; refusing overwrite.' }
    Copy-Item -LiteralPath $apk -Destination $destination
    Get-Item -LiteralPath $destination | Select-Object FullName,Length,LastWriteTime
    Get-FileHash -LiteralPath $destination -Algorithm SHA256
    if ($Mode -eq 'Debug') { Write-Warning 'Local test only. Debug signed and connected to the live database; not a production-ready release.' }
} finally {
    Pop-Location
    $env:ANDROID_HOME = $previousAndroidHome
    $env:ANDROID_SDK_ROOT = $previousAndroidRoot
}
