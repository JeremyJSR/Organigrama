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
    echo  Primera vez: instalando dependencias, espera un momento...
    call npm install
    echo.
)

REM Liberar puerto 3000 si estaba en uso
for /f "tokens=5" %%a in ('netstat -aon ^| findstr ":3000 " 2^>nul') do (
    taskkill /PID %%a /F >nul 2>&1
)

REM Abrir navegador tras 2 segundos
start /B cmd /c "timeout /t 2 /nobreak >nul && start http://localhost:3000/organigrama"

echo  Iniciando servidor... (el navegador se abrira solo)
echo.
echo  Acceso desde otros dispositivos en la misma red WiFi:
for /f "tokens=2 delims=:" %%a in ('ipconfig ^| findstr /i "IPv4"') do (
    setlocal enabledelayedexpansion
    set RAW=%%a
    set RAW=!RAW: =!
    if not "!RAW!"=="" echo    http://!RAW!:3000/organigrama
    endlocal
)
echo.
echo  Deja esta ventana abierta. Ciérrala para apagar el servidor.
echo  =============================================
echo.

node app.js
