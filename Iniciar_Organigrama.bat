@echo off
cd /d "%~dp0"
echo Carpeta: %CD%
echo.

if not exist "app.js" (
    echo [ERROR] No se encuentra app.js en esta carpeta.
    echo Asegurate de ejecutar este archivo desde la carpeta del proyecto.
    pause
    exit /b
)

if not exist "node_modules" (
    echo Instalando dependencias por primera vez, espera...
    call npm install
    echo.
)

echo Iniciando servidor...
start "" http://localhost:3000/organigrama
node app.js
pause
