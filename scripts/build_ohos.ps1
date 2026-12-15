# SPDX-License-Identifier: GPL-3.0-or-later
param(
    [ValidateSet('debug', 'profile', 'release')]
    [string]$Mode = 'release',
    [string]$FlutterSdk = '',
    [string]$DevEcoStudio = $(if ($env:DEVECO_STUDIO_HOME) { $env:DEVECO_STUDIO_HOME } else { 'D:\DevEco-Studio' }),
    [switch]$SkipPubGet
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot

try {
    if ([string]::IsNullOrWhiteSpace($FlutterSdk)) {
        $local350 = Join-Path $repoRoot '.dart_tool\toolchains\flutter-ohos-3.50'
        if ($env:FLUTTER_OHOS_SDK) {
            $FlutterSdk = $env:FLUTTER_OHOS_SDK
        } elseif (Test-Path -LiteralPath (Join-Path $local350 'bin\flutter.bat')) {
            $FlutterSdk = $local350
        } else {
            $FlutterSdk = 'D:\Projects\HarmonyOS-Dev\flclashohos\.dart_tool\toolchains\flutter-ohos'
        }
    }

    $flutterBat = Join-Path $FlutterSdk 'bin\flutter.bat'
    if (-not (Test-Path -LiteralPath $flutterBat)) {
        throw "Flutter for OpenHarmony SDK not found at: $flutterBat"
    }

    $engineVersionFile = Join-Path $FlutterSdk 'bin\internal\engine.version'
    if ([string]::IsNullOrWhiteSpace($env:FLUTTER_PREBUILT_ENGINE_VERSION) -and (Test-Path -LiteralPath $engineVersionFile)) {
        $pinnedEngine = (Get-Content -LiteralPath $engineVersionFile -Raw).Trim()
        if (-not [string]::IsNullOrWhiteSpace($pinnedEngine)) {
            $env:FLUTTER_PREBUILT_ENGINE_VERSION = $pinnedEngine
        }
    }

    $env:HOS_SDK_HOME = Join-Path $DevEcoStudio 'sdk'
    $env:OHOS_NDK_HOME = Join-Path $env:HOS_SDK_HOME 'default\openharmony'
    $env:DEVECO_SDK_HOME = $env:HOS_SDK_HOME
    $ohpmBin = Join-Path $DevEcoStudio 'tools\ohpm\bin'
    $hvigorBin = Join-Path $DevEcoStudio 'tools\hvigor\bin'
    $nodeBin = Join-Path $DevEcoStudio 'tools\node'
    $env:PATH = "$ohpmBin;$hvigorBin;$nodeBin;$env:PATH"

    if (-not $SkipPubGet) {
        Write-Host '[1/3] Running flutter pub get...'
        & $flutterBat pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed ($LASTEXITCODE)" }
    }

    Write-Host '[2/4] Patching UI dependencies for TargetPlatform.ohos...'
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'patch_ohos_ui_dependencies.ps1')
    if ($LASTEXITCODE -ne 0) { throw "patch_ohos_ui_dependencies.ps1 failed ($LASTEXITCODE)" }

    Write-Host '[3/4] Patching sqlite3 native hook for OpenHarmony musl...'
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'patch_ohos_sqlite.ps1')
    if ($LASTEXITCODE -ne 0) { throw "patch_ohos_sqlite.ps1 failed ($LASTEXITCODE)" }

    $unsignedHap = Join-Path $repoRoot 'ohos\entry\build\default\outputs\default\entry-default-unsigned.hap'
    $signedHap = Join-Path $repoRoot 'ohos\entry\build\default\outputs\default\entry-default-signed.hap'
    Remove-Item -Force -ErrorAction SilentlyContinue $unsignedHap, $signedHap

    Write-Host "[4/4] Building HarmonyOS HAP ($Mode)..."
    $buildArgs = @('build', 'hap', "--$Mode", '--no-pub')
    $buildProfile = Join-Path $repoRoot 'ohos\build-profile.json5'
    if (Test-Path -LiteralPath $buildProfile) {
        $profileText = Get-Content -LiteralPath $buildProfile -Raw
        if ($profileText -match '"signingConfigs"\s*:\s*\[\s*\]') {
            $buildArgs += '--no-codesign'
        }
    }
    & $flutterBat @buildArgs
    $buildExit = $LASTEXITCODE

    if (Test-Path -LiteralPath $signedHap) {
        $item = Get-Item -LiteralPath $signedHap
        Write-Host "SUCCESS (signed HAP): $($item.FullName) ($($item.Length) bytes)"
        exit 0
    }
    if (Test-Path -LiteralPath $unsignedHap) {
        $item = Get-Item -LiteralPath $unsignedHap
        Write-Host "SUCCESS (unsigned HAP): $($item.FullName) ($($item.Length) bytes)"
        Write-Host "Note: Configure signing in DevEco Studio (File -> Project Structure -> Signing Configs) to produce a signed HAP."
        exit 0
    }
    throw "HAP build failed (exit code $buildExit) and no HAP artifact was produced."
} finally {
    Pop-Location
}
