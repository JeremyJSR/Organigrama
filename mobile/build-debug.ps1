# Compila la APK debug del PoC (y de la futura app) en este PC.
# Uso:  powershell -ExecutionPolicy Bypass -File .\build-debug.ps1

$ErrorActionPreference = 'Stop'

$jdk = Get-ChildItem (Join-Path $env:USERPROFILE '.jdks') -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'jdk-21*' -and (Test-Path (Join-Path $_.FullName 'bin\java.exe')) } |
    Select-Object -First 1

if (-not $jdk) {
    throw 'No se encontro un JDK 21 en %USERPROFILE%\.jdks. Instalalo antes de compilar.'
}

$env:JAVA_HOME = $jdk.FullName
$env:ANDROID_HOME = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME

& (Join-Path $PSScriptRoot 'sync-node.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Fallo la sincronizacion del proyecto Node.' }

Push-Location $PSScriptRoot
try {
    npm.cmd install --no-audit --no-fund
    npx.cmd cap sync android
    Push-Location android
    try {
        .\gradlew.bat assembleDebug
    } finally {
        Pop-Location
    }
} finally {
    Pop-Location
}

$apk = Join-Path $PSScriptRoot 'android\app\build\outputs\apk\debug\app-debug.apk'
Write-Host ''
Write-Host "APK: $apk"
