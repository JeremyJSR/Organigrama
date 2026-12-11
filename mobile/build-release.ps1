# Compila la APK release firmada de Organigrama.
# Requiere mobile\keystore\keystore.properties y el .jks correspondiente.
# Uso:  powershell -ExecutionPolicy Bypass -File .\build-release.ps1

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

$keystoreProps = Join-Path $PSScriptRoot 'keystore\keystore.properties'
$keystoreFile = Join-Path $PSScriptRoot 'keystore\organigrama-release.jks'
if (-not (Test-Path $keystoreProps) -or -not (Test-Path $keystoreFile)) {
    throw 'Falta el keystore o mobile\keystore\keystore.properties. No se puede firmar la APK.'
}

& (Join-Path $PSScriptRoot 'sync-node.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Fallo la sincronizacion del proyecto Node.' }

Push-Location $PSScriptRoot
try {
    npx.cmd cap sync android
    if ($LASTEXITCODE -ne 0) { throw 'Fallo cap sync android.' }
    Push-Location android
    try {
        .\gradlew.bat assembleRelease
        if ($LASTEXITCODE -ne 0) { throw 'Fallo gradlew assembleRelease.' }
    } finally {
        Pop-Location
    }
} finally {
    Pop-Location
}

$apk = Join-Path $PSScriptRoot 'android\app\build\outputs\apk\release\app-release.apk'
Write-Host ''
Write-Host "APK release firmada: $apk"
