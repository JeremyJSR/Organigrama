# Copia la app de escritorio al proyecto Node que se empaqueta en la APK
# e instala sus dependencias de producción.
# Uso:  powershell -ExecutionPolicy Bypass -File .\sync-node.ps1

$ErrorActionPreference = 'Stop'

$repo = Split-Path $PSScriptRoot -Parent
$destino = Join-Path $PSScriptRoot 'www\nodejs'

foreach ($elemento in @('app.js', 'lib', 'views', 'public')) {
    $origen = Join-Path $repo $elemento
    $copia = Join-Path $destino $elemento
    if (-not (Test-Path $origen)) {
        throw "No existe $origen"
    }
    if (Test-Path $copia) {
        Remove-Item $copia -Recurse -Force
    }
    Copy-Item $origen $copia -Recurse -Force
}

Push-Location $destino
try {
    npm.cmd install --omit=dev --no-audit --no-fund
} finally {
    Pop-Location
}

Write-Host "Proyecto Node sincronizado en $destino"
