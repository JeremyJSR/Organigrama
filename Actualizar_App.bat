@echo off
cd /d "%~dp0"
title Sincronizar Organigrama
echo.
echo  =============================================
echo    SINCRONIZAR ORGANIGRAMA CON GITHUB
echo  =============================================
echo.

where git >nul 2>&1
if %errorlevel% neq 0 (
    echo  [ERROR] Git no esta instalado.
    echo  Descargalo en: https://git-scm.com
    pause
    exit /b
)

REM Subir cambios locales (base de datos actualizada)
echo  Subiendo cambios locales...
git add organigrama.db
git commit -m "Actualizar base de datos" >nul 2>&1
git push

REM Descargar cambios del otro ordenador
echo  Descargando cambios remotos...
git pull

echo.
echo  Actualizando dependencias si hay cambios en el codigo...
call npm install --silent

echo.
echo  =============================================
echo  Sincronizacion completada.
echo  Abre Iniciar_Organigrama.bat para usar la app.
echo  =============================================
echo.
pause
