# Compila el lanzador Organigrama.exe (WinExe, sin consola) con el csc.exe
# que ya viene con .NET Framework 4.8 en Windows 10/11.
#
# Uso:
#   powershell -NoProfile -ExecutionPolicy Bypass -File desktop\build-launcher.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File desktop\build-launcher.ps1 -Salida "C:\ruta\Organigrama.exe"
param(
    [string]$Salida = (Join-Path $PSScriptRoot 'build\Organigrama.exe')
)

$ErrorActionPreference = 'Stop'

$fuente = Join-Path $PSScriptRoot 'launcher\OrganigramaLauncher.cs'
$icono = Join-Path $PSScriptRoot 'icon.ico'

if (-not (Test-Path $fuente)) { throw "No se encuentra $fuente" }
if (-not (Test-Path $icono)) {
    Write-Output 'icon.ico no existe; generandolo...'
    & (Join-Path $PSScriptRoot 'make-icon.ps1')
    if (-not (Test-Path $icono)) { throw "No se pudo generar $icono" }
}

$candidatos = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
)
$csc = $candidatos | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $csc) {
    throw 'No se encuentra csc.exe. Instala .NET Framework 4.8 (viene con Windows 10/11).'
}

$dir = Split-Path -Parent $Salida
if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

$argumentos = @(
    '/nologo',
    '/target:winexe',
    '/platform:anycpu',
    '/optimize+',
    '/codepage:65001',
    ('/win32icon:' + $icono),
    ('/out:' + $Salida),
    '/reference:System.dll',
    '/reference:System.Drawing.dll',
    '/reference:System.Windows.Forms.dll',
    $fuente
)

Write-Output ('Compilando con: ' + $csc)
& $csc $argumentos
if ($LASTEXITCODE -ne 0) { throw ('csc.exe fallo con codigo ' + $LASTEXITCODE) }
if (-not (Test-Path $Salida)) { throw "No se genero $Salida" }

# Comprobacion del subsistema PE: 2 = GUI (sin ventana de consola), 3 = consola.
$bytes = [System.IO.File]::ReadAllBytes($Salida)
$peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
$opcional = $peOffset + 24
$magia = [BitConverter]::ToUInt16($bytes, $opcional)
if ($magia -ne 0x10B -and $magia -ne 0x20B) { throw 'El ejecutable generado no tiene un cabecero PE valido.' }
$subsistema = [BitConverter]::ToUInt16($bytes, $opcional + 0x44)
if ($subsistema -ne 2) { throw ('El ejecutable no es GUI (subsistema ' + $subsistema + '); abriria una consola.') }

$info = Get-Item $Salida
Write-Output ('Lanzador generado: ' + $info.FullName)
Write-Output ('  Tamano: ' + $info.Length + ' bytes')
Write-Output ('  Subsistema: GUI (sin ventana de consola)')
Write-Output ('  Icono: ' + $icono)
