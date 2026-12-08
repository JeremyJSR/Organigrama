@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"
title Organigrama

echo  Carpeta: %CD%
echo.

where node >nul 2>&1
if errorlevel 1 (
    echo  [ERROR] Node.js no esta instalado o no esta en el PATH.
    echo          Instala Node.js desde https://nodejs.org y vuelve a intentarlo.
    pause
    exit /b 1
)

if not exist "app.js" (
    echo  [ERROR] No se encuentra app.js en esta carpeta.
    echo          Ejecuta este archivo desde la carpeta del proyecto.
    pause
    exit /b 1
)

where npm >nul 2>&1
if errorlevel 1 (
    echo  [ERROR] npm no esta disponible. Reinstala Node.js.
    pause
    exit /b 1
)

REM ============================================================
REM  Dependencias: instalar solo si faltan o si cambiaron
REM ============================================================
set "INSTALAR=0"
if not exist "node_modules" set "INSTALAR=1"
if "!INSTALAR!"=="0" if not exist "node_modules\.package-lock.json" set "INSTALAR=1"

if "!INSTALAR!"=="0" if exist "package-lock.json" (
    for /f %%R in ('powershell -NoProfile -Command "if ((Get-Item 'package-lock.json').LastWriteTime -gt (Get-Item 'node_modules\.package-lock.json').LastWriteTime) { '1' } else { '0' }" 2^>nul') do set "INSTALAR=%%R"
)

REM Comprobacion final: que todas las dependencias declaradas existan
if "!INSTALAR!"=="0" (
    call npm ls --depth=0 >nul 2>&1
    if errorlevel 1 set "INSTALAR=1"
)

if "!INSTALAR!"=="1" (
    echo  Instalando/actualizando dependencias, espera...
    call npm install --no-audit --no-fund
    if errorlevel 1 (
        echo.
        echo  [ERROR] No se pudieron instalar las dependencias.
        echo          Revisa tu conexion a Internet e intentalo de nuevo.
        pause
        exit /b 1
    )
    echo  Dependencias listas.
    echo.
)

REM ============================================================
REM  Evitar dos servidores en el mismo puerto
REM ============================================================
set "PID_APP="
for /f "tokens=5" %%P in ('netstat -ano ^| findstr /C:"LISTENING" ^| findstr /C:":3000 "') do set "PID_APP=%%P"

if defined PID_APP (
    echo  La aplicacion ya esta en marcha en http://localhost:3000
    echo  No se inicia otra copia para no dejar procesos duplicados.
    start "" http://localhost:3000/organigrama
    timeout /t 2 /nobreak >nul
    exit /b 0
)

REM ============================================================
REM  Arranque limpio
REM ============================================================
echo  Iniciando servidor en http://localhost:3000
echo  Para detenerlo, cierra esta ventana o pulsa Ctrl+C.
echo.

REM Abre el navegador 2 segundos despues, cuando el servidor ya escucha
start "" powershell -NoProfile -WindowStyle Hidden -Command "Start-Sleep -Seconds 2; Start-Process 'http://localhost:3000/organigrama'"

node app.js

echo.
echo  El servidor se ha detenido.
pause
exit /b 0
