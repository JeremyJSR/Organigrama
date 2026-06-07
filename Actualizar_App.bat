@echo off
title Actualizar Organigrama
cd /d "%~dp0"

echo.
echo  =============================================
echo    ACTUALIZAR ORGANIGRAMA
echo  =============================================
echo.

REM Verificar Git
where git >nul 2>&1
if %errorlevel% neq 0 (
    echo  [ERROR] Git no esta instalado.
    echo  Descargalo en: https://git-scm.com
    echo.
    pause
    exit /b
)

echo  Descargando actualizaciones de GitHub...
git pull

echo.
echo  Actualizando dependencias si hay nuevas...
npm install

echo.
echo  =============================================
echo  Actualizacion completada.
echo  Abre Iniciar_Organigrama.bat para usar la app.
echo  =============================================
echo.
pause
