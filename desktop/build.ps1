# Empaqueta Organigrama para Windows x64 en una carpeta portable y un ZIP
# listo para GitHub Releases.
#
# Resultado (por defecto):
#   desktop\dist\Organigrama-<version>-win-x64\
#   desktop\dist\Organigrama-<version>-win-x64.zip
#   desktop\dist\Organigrama-<version>-win-x64.zip.sha256
#
# Uso:
#   powershell -NoProfile -ExecutionPolicy Bypass -File desktop\build.ps1
#   ... -Version 1.0.1
#   ... -NodeVersion v24.24.0
#   ... -Probar        (arranca el paquete y comprueba /health)
#
# Requiere npm en el PATH (solo para instalar las dependencias de produccion)
# e internet la primera vez para descargar Node 24 LTS x64 (se cachea).
param(
    [string]$Version = '',
    [string]$NodeVersion = '',
    [switch]$Probar
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

$repo = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $PSScriptRoot 'dist'
$cacheDir = Join-Path $distDir 'cache'

if (-not $Version) {
    $paquete = Get-Content (Join-Path $repo 'package.json') -Raw | ConvertFrom-Json
    $Version = $paquete.version
}
if (-not $Version) { throw 'No se pudo determinar la version del paquete.' }

$nombre = 'Organigrama-' + $Version + '-win-x64'
$carpeta = Join-Path $distDir $nombre
$zip = Join-Path $distDir ($nombre + '.zip')
$sha = $zip + '.sha256'

Write-Output ('Version del paquete: ' + $Version)
New-Item -ItemType Directory -Path $distDir -Force | Out-Null
New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null

# ---------------------------------------------------------------- Node 24 LTS
function Resolver-NodeVersion([string]$pedida) {
    if ($pedida) { return $pedida }
    $indice = (Invoke-WebRequest 'https://nodejs.org/dist/index.json' -UseBasicParsing -TimeoutSec 60).Content | ConvertFrom-Json
    $lts = @($indice | Where-Object { $_.version -like 'v24.*' -and $_.lts })
    if ($lts.Count -eq 0) { throw 'No se encontro ninguna version Node 24 LTS en nodejs.org.' }
    $lts = $lts | Sort-Object { [version]$_.version.Substring(1) } -Descending
    return $lts[0].version
}

function Obtener-Node([string]$version) {
    $archivo = 'node-' + $version + '-win-x64.zip'
    $url = 'https://nodejs.org/dist/' + $version + '/' + $archivo
    $destino = Join-Path $cacheDir $archivo

    Write-Host ('Node: ' + $version + ' (x64)')
    $sumas = (Invoke-WebRequest ('https://nodejs.org/dist/' + $version + '/SHASUMS256.txt') -UseBasicParsing -TimeoutSec 60).Content
    $linea = ($sumas -split "`n") | Where-Object { $_ -match ('  ' + [regex]::Escape($archivo) + '\s*$') } | Select-Object -First 1
    if (-not $linea) { throw ('No hay SHA-256 para ' + $archivo + ' en SHASUMS256.txt') }
    $esperado = ($linea.Trim() -split '\s+')[0]

    $valido = $false
    if (Test-Path $destino) {
        $actual = (Get-FileHash $destino -Algorithm SHA256).Hash
        if ($actual -eq $esperado) { $valido = $true; Write-Host '  ZIP de Node en cache y verificado.' }
        else { Write-Host '  El ZIP en cache no coincide; se descarga de nuevo.'; Remove-Item $destino -Force }
    }
    if (-not $valido) {
        Write-Host ('  Descargando ' + $url)
        Invoke-WebRequest $url -OutFile $destino -UseBasicParsing -TimeoutSec 600
        $actual = (Get-FileHash $destino -Algorithm SHA256).Hash
        if ($actual -ne $esperado) {
            Remove-Item $destino -Force -ErrorAction SilentlyContinue
            throw ('SHA-256 incorrecto para ' + $archivo + ': esperado ' + $esperado + ', obtenido ' + $actual)
        }
        Write-Host '  Descarga verificada con SHA-256.'
    }

    $extraido = Join-Path $cacheDir ('node-' + $version + '-win-x64')
    if (Test-Path $extraido) { Remove-Item $extraido -Recurse -Force }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($destino, $extraido)

    $carpetaNode = Join-Path $extraido ('node-' + $version + '-win-x64')
    if (-not (Test-Path (Join-Path $carpetaNode 'node.exe'))) {
        throw 'El ZIP de Node no contiene node.exe en la ruta esperada.'
    }
    return $carpetaNode
}

$nodeVersion = Resolver-NodeVersion $NodeVersion
$nodeDir = Obtener-Node $nodeVersion

# ------------------------------------------------------------ Carpeta de salida
if (Test-Path $carpeta) { Remove-Item $carpeta -Recurse -Force }
if (Test-Path $zip) { Remove-Item $zip -Force }
if (Test-Path $sha) { Remove-Item $sha -Force }
New-Item -ItemType Directory -Path $carpeta -Force | Out-Null
$runtime = Join-Path $carpeta 'runtime'
$appDir = Join-Path $carpeta 'app'
New-Item -ItemType Directory -Path $runtime -Force | Out-Null
New-Item -ItemType Directory -Path $appDir -Force | Out-Null

Write-Output 'Copiando runtime de Node...'
Copy-Item (Join-Path $nodeDir 'node.exe') (Join-Path $runtime 'node.exe')
foreach ($licencia in @('LICENSE', 'LICENSE.txt')) {
    $origen = Join-Path $nodeDir $licencia
    if (Test-Path $origen) { Copy-Item $origen (Join-Path $runtime 'LICENSE-node.txt'); break }
}

Write-Output 'Copiando aplicacion...'
Copy-Item (Join-Path $repo 'app.js') $appDir
Copy-Item (Join-Path $repo 'lib') $appDir -Recurse
Copy-Item (Join-Path $repo 'views') $appDir -Recurse
Copy-Item (Join-Path $repo 'public') $appDir -Recurse

# Manifest minimo: sin better-sqlite3 (en el paquete se usa node:sqlite).
$raiz = Get-Content (Join-Path $repo 'package.json') -Raw | ConvertFrom-Json
$dependencias = [ordered]@{}
foreach ($dep in $raiz.dependencies.PSObject.Properties) {
    if ($dep.Name -eq 'better-sqlite3') { continue }
    $dependencias[$dep.Name] = $dep.Value
}
$manifest = [ordered]@{
    name = 'organigrama'
    version = $Version
    private = $true
    type = 'commonjs'
    dependencies = $dependencias
}
[System.IO.File]::WriteAllText(
    (Join-Path $appDir 'package.json'),
    ($manifest | ConvertTo-Json -Depth 5),
    (New-Object System.Text.UTF8Encoding($false)))

Write-Output 'Instalando dependencias de produccion (npm)...'
Push-Location $appDir
try {
    & npm install --omit=dev --no-audit --no-fund --loglevel=error
    if ($LASTEXITCODE -ne 0) { throw ('npm install fallo con codigo ' + $LASTEXITCODE) }
} finally {
    Pop-Location
}
if (Test-Path (Join-Path $appDir 'node_modules\better-sqlite3')) {
    throw 'better-sqlite3 se ha colado en el paquete: revisa las dependencias.'
}

Write-Output 'Compilando el lanzador...'
& (Join-Path $PSScriptRoot 'build-launcher.ps1') -Salida (Join-Path $carpeta 'Organigrama.exe')
if ($LASTEXITCODE -ne 0) { throw 'Fallo al compilar el lanzador.' }

Copy-Item (Join-Path $PSScriptRoot 'LEEME.txt') $carpeta

# ------------------------------------------------------------------- Prueba
if ($Probar) {
    Write-Output 'Probando el paquete (arranque real y /health)...'
    $datos = Join-Path $env:TEMP ('org-build-' + (Get-Random))
    $puerto = 3235
    while ($true) {
        try {
            $sonda = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $puerto)
            $sonda.Start()
            $sonda.Stop()
            break
        } catch {
            $puerto++
        }
    }

    $env:ORGANIGRAMA_DATA_DIR = $datos
    $env:ORGANIGRAMA_PORT = [string]$puerto
    $env:ORGANIGRAMA_NO_OPEN = '1'
    $env:ORGANIGRAMA_SILENT_ERRORS = '1'
    $env:ORGANIGRAMA_AUTOEXIT_MS = '6000'
    $env:ORGANIGRAMA_MUTEX = 'Local\OrganigramaPrueba_' + [Guid]::NewGuid().ToString('N')
    $proceso = $null
    try {
        $proceso = Start-Process (Join-Path $carpeta 'Organigrama.exe') -PassThru
        $limite = (Get-Date).AddSeconds(60)
        $salud = $null
        while ((Get-Date) -lt $limite) {
            try {
                $respuesta = Invoke-WebRequest ('http://127.0.0.1:' + $puerto + '/health') -UseBasicParsing -TimeoutSec 2
                $salud = $respuesta.Content | ConvertFrom-Json
                break
            } catch { }
            if ($proceso.HasExited) { break }
            Start-Sleep -Milliseconds 400
        }
        if (-not $salud) {
            $registro = Join-Path $datos 'logs\lanzador.log'
            $cola = ''
            if (Test-Path $registro) { $cola = (Get-Content $registro -Tail 15 -Encoding UTF8) -join "`n" }
            throw ('La prueba del paquete no obtuvo /health.' + "`n" + $cola)
        }
        if ($salud.app -ne 'organigrama') { throw 'La instancia no se identifica como Organigrama.' }
        $proceso.WaitForExit(30000) | Out-Null
        Write-Output ('  Prueba OK: sqlite=' + $salud.sqlite + ' node=' + $salud.node + ' auto-cierre=' + $proceso.HasExited)
    } finally {
        if ($proceso -and -not $proceso.HasExited) { Stop-Process -Id $proceso.Id -Force -ErrorAction SilentlyContinue }
        foreach ($variable in @('ORGANIGRAMA_DATA_DIR', 'ORGANIGRAMA_PORT', 'ORGANIGRAMA_NO_OPEN', 'ORGANIGRAMA_SILENT_ERRORS', 'ORGANIGRAMA_AUTOEXIT_MS', 'ORGANIGRAMA_MUTEX')) {
            Remove-Item ('Env:' + $variable) -ErrorAction SilentlyContinue
        }
        Start-Sleep -Milliseconds 800
        Remove-Item $datos -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ----------------------------------------------------------------------- ZIP
Write-Output 'Creando ZIP...'

# .NET Framework crea las entradas con "\"; el estandar ZIP usa "/". Se escribe
# a mano para que el paquete funcione igual en Windows, Linux y macOS.
function Crear-ZipEstandar([string]$origen, [string]$destino) {
    $flujo = [System.IO.File]::Create($destino)
    $archivo = New-Object System.IO.Compression.ZipArchive($flujo, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $base = (Get-Item $origen).FullName.TrimEnd('\')
        foreach ($item in (Get-ChildItem $origen -Recurse -File)) {
            $relativa = $item.FullName.Substring($base.Length + 1).Replace('\', '/')
            $entrada = $archivo.CreateEntry($relativa, [System.IO.Compression.CompressionLevel]::Optimal)
            $entrada.LastWriteTime = $item.LastWriteTime
            $salida = $entrada.Open()
            try {
                $entradaArchivo = [System.IO.File]::OpenRead($item.FullName)
                try { $entradaArchivo.CopyTo($salida) } finally { $entradaArchivo.Dispose() }
            } finally {
                $salida.Dispose()
            }
        }
    } finally {
        $archivo.Dispose()
        $flujo.Dispose()
    }
}

Crear-ZipEstandar $carpeta $zip

$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
Set-Content -Path $sha -Value ($hash + '  ' + (Split-Path -Leaf $zip)) -Encoding ASCII

$tamCarpeta = (Get-ChildItem $carpeta -Recurse -File | Measure-Object Length -Sum).Sum
Write-Output ''
Write-Output 'Paquete listo:'
Write-Output ('  Carpeta: ' + $carpeta)
Write-Output ('  ZIP:     ' + $zip)
Write-Output ('  SHA-256: ' + $sha)
Write-Output ('  Version Node: ' + $nodeVersion)
Write-Output ('  Tamano sin comprimir: ' + [math]::Round($tamCarpeta / 1MB, 1) + ' MB')
Write-Output ('  Tamano ZIP: ' + [math]::Round((Get-Item $zip).Length / 1MB, 1) + ' MB')
Write-Output ('  Hash: ' + $hash)
