# Genera desktop/icon.ico a partir de un diseno vectorial propio:
# cuadro azul redondeado con un organigrama blanco (1 jefe -> 3 puestos).
# Uso: powershell -ExecutionPolicy Bypass -File desktop\make-icon.ps1
param(
    [string]$Salida = (Join-Path $PSScriptRoot 'icon.ico')
)

Add-Type -AssemblyName System.Drawing

$ErrorActionPreference = 'Stop'

function New-RoundedPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

function New-SmallIconBitmap([int]$size) {
    # Para 16-24 px se usa un diseno simplificado con huecos mas grandes,
    # pensado para que se lea en la bandeja del sistema y en el Explorador.
    $u = $size / 16.0
    $bmp = New-Object System.Drawing.Bitmap -ArgumentList $size, $size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.ScaleTransform($u, $u)

        $fondoRect = New-Object System.Drawing.RectangleF(0.5, 0.5, 15, 15)
        $degradado = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            $fondoRect,
            [System.Drawing.Color]::FromArgb(255, 43, 140, 255),
            [System.Drawing.Color]::FromArgb(255, 0, 88, 200),
            45.0)
        $fondo = New-RoundedPath 0.5 0.5 15 15 3.4
        $g.FillPath($degradado, $fondo)
        $fondo.Dispose()
        $degradado.Dispose()

        $blanco = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
        $jefe = New-RoundedPath 5.2 2.6 5.6 3.4 0.9
        $g.FillPath($blanco, $jefe)
        $jefe.Dispose()
        $g.FillRectangle($blanco, 7.6, 5.9, 0.8, 1.7)
        $g.FillRectangle($blanco, 3.2, 7.5, 9.6, 0.8)
        foreach ($x in @(3.2, 7.6, 12.0)) { $g.FillRectangle($blanco, $x, 8.2, 0.8, 1.0) }
        foreach ($x in @(2.1, 6.5, 10.9)) {
            $nodo = New-RoundedPath $x 9.2 3.0 3.2 0.7
            $g.FillPath($blanco, $nodo)
            $nodo.Dispose()
        }
        $blanco.Dispose()
    } finally {
        $g.Dispose()
    }
    return $bmp
}

function New-IconBitmap([int]$size) {
    if ($size -le 24) { return New-SmallIconBitmap $size }
    # Se dibuja siempre sobre un lienzo logico de 1024x1024 y se escala.
    $escala = $size / 1024.0
    $bmp = New-Object System.Drawing.Bitmap -ArgumentList $size, $size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.ScaleTransform($escala, $escala)

        # Fondo: cuadrado redondeado con degradado azul.
        $fondoRect = New-Object System.Drawing.RectangleF(40, 40, 944, 944)
        $degradado = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            $fondoRect,
            [System.Drawing.Color]::FromArgb(255, 43, 140, 255),
            [System.Drawing.Color]::FromArgb(255, 0, 88, 200),
            45.0)
        $fondo = New-RoundedPath 40 40 944 944 210
        $g.FillPath($degradado, $fondo)
        $fondo.Dispose()
        $degradado.Dispose()

        $blanco = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)

        # Jefe (nodo superior).
        $jefe = New-RoundedPath 362 224 300 210 46
        $g.FillPath($blanco, $jefe)
        $jefe.Dispose()

        # Conectores.
        $g.FillRectangle($blanco, 485, 420, 54, 110)    # vertical jefe -> barra
        $g.FillRectangle($blanco, 250, 512, 524, 54)    # barra horizontal
        $g.FillRectangle($blanco, 223, 552, 54, 50)     # bajada izquierda
        $g.FillRectangle($blanco, 485, 552, 54, 50)     # bajada central
        $g.FillRectangle($blanco, 747, 552, 54, 50)     # bajada derecha

        # Tres puestos (nodos inferiores).
        foreach ($x in @(125, 387, 649)) {
            $nodo = New-RoundedPath $x 587 250 210 44
            $g.FillPath($blanco, $nodo)
            $nodo.Dispose()
        }

        $blanco.Dispose()
    } finally {
        $g.Dispose()
    }
    return $bmp
}

# Windows usa estos tamanos en escritorio, barra de tareas, Explorador y Alt+Tab.
$tamanos = @(16, 24, 32, 48, 64, 128, 256)

function Get-DibBytes([System.Drawing.Bitmap]$bmp) {
    # Entrada de icono clasica (DIB 32 bpp + mascara AND), compatible con
    # cualquier version de Windows y con System.Drawing en .NET Framework.
    $w = $bmp.Width
    $h = $bmp.Height
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $datos = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $paso = $datos.Stride
        $buffer = New-Object byte[] ($paso * $h)
        [System.Runtime.InteropServices.Marshal]::Copy($datos.Scan0, $buffer, 0, $buffer.Length)
    } finally {
        $bmp.UnlockBits($datos)
    }

    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    try {
        # BITMAPINFOHEADER
        $bw.Write([uint32]40)
        $bw.Write([int32]$w)
        $bw.Write([int32]($h * 2))   # alto x2: imagen + mascara
        $bw.Write([uint16]1)
        $bw.Write([uint16]32)
        $bw.Write([uint32]0)         # BI_RGB
        $bw.Write([uint32]($w * $h * 4))
        $bw.Write([int32]0)
        $bw.Write([int32]0)
        $bw.Write([uint32]0)
        $bw.Write([uint32]0)
        # Pixeles BGRA de abajo arriba.
        for ($y = $h - 1; $y -ge 0; $y--) {
            $bw.Write($buffer, $y * $paso, $w * 4)
        }
        # Mascara AND a cero (el canal alfa manda).
        $pasoMascara = [int]([math]::Floor(($w + 31) / 32) * 4)
        $mascara = New-Object byte[] ($pasoMascara * $h)
        $bw.Write($mascara, 0, $mascara.Length)
    } finally {
        $bw.Dispose()
    }
    $resultado = $ms.ToArray()
    $ms.Dispose()
    return $resultado
}

$imagenes = New-Object System.Collections.ArrayList
foreach ($t in $tamanos) {
    $bmp = New-IconBitmap $t
    $bytes = Get-DibBytes $bmp
    $bmp.Dispose()
    [void]$imagenes.Add(@{ Tamano = $t; Bytes = $bytes })
}

$dir = Split-Path -Parent $Salida
if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

$fs = [System.IO.File]::Create($Salida)
$bw = New-Object System.IO.BinaryWriter($fs)
try {
    # ICONDIR
    $bw.Write([uint16]0)                 # reservado
    $bw.Write([uint16]1)                 # tipo: icono
    $bw.Write([uint16]$imagenes.Count)   # numero de imagenes

    $offset = 6 + (16 * $imagenes.Count)
    foreach ($img in $imagenes) {
        $t = [int]$img.Tamano
        $bw.Write([byte]($(if ($t -ge 256) { 0 } else { $t })))  # ancho
        $bw.Write([byte]($(if ($t -ge 256) { 0 } else { $t })))  # alto
        $bw.Write([byte]0)               # colores de paleta
        $bw.Write([byte]0)               # reservado
        $bw.Write([uint16]1)             # planos
        $bw.Write([uint16]32)            # bits por pixel
        $bw.Write([uint32]$img.Bytes.Length)
        $bw.Write([uint32]$offset)
        $offset += $img.Bytes.Length
    }
    foreach ($img in $imagenes) { $bw.Write([byte[]]$img.Bytes) }
} finally {
    $bw.Dispose()
    $fs.Dispose()
}

$info = Get-Item $Salida
Write-Output ("Icono generado: " + $info.FullName + " (" + $info.Length + " bytes, " + $imagenes.Count + " tamanos)")
