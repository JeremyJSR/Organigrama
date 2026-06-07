@echo off
title Organigrama Congregacion
cd /d "%~dp0"

echo.
echo  =============================================
echo    ORGANIGRAMA - Reunion Vida y Ministerio
echo  =============================================
echo.

REM Verificar Node.js
where node >nul 2>&1
if %errorlevel% neq 0 (
    echo  [ERROR] Node.js no esta instalado.
    echo  Descargalo en: https://nodejs.org  (version LTS)
    echo.
    pause
    exit /b
)

REM Instalar dependencias si no existen (primera vez)
if not exist "node_modules" (
    echo  Primera vez detectada - instalando dependencias...
    npm install
    echo  Listo.
    echo.
)

REM Matar proceso previo en puerto 3000
for /f "tokens=5" %%a in ('netstat -aon ^| findstr ":3000 " 2^>nul') do (
    taskkill /PID %%a /F >nul 2>&1
)

echo  Iniciando servidor...
start /B node app.js
timeout /t 2 /nobreak >nul
start http://localhost:3000/organigrama

echo  Aplicacion abierta en el navegador.
echo.
echo  Acceso desde otros dispositivos en la misma red:
for /f "tokens=2 delims=:" %%a in ('ipconfig ^| findstr /i "IPv4"') do (
    setlocal enabledelayedexpansion
    set RAW=%%a
    set RAW=!RAW: =!
    if not "!RAW!"=="" echo    http://!RAW!:3000/organigrama
    endlocal
)
echo.
echo  Deja esta ventana abierta mientras usas la aplicacion.
echo  Cierra esta ventana para apagar el servidor.
echo  =============================================
echo.
node app.js
