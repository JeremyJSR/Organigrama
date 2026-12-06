@echo off
setlocal enabledelayedexpansion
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
    pause & exit /b
)

REM Copia de seguridad antes de tocar nada
echo  Guardando copia de seguridad local...
copy /Y organigrama.db organigrama_backup.db >nul
echo  Copia guardada como organigrama_backup.db
echo.

REM Subir cambios locales (base de datos y codigo)
echo  Subiendo cambios de la app y la base de datos...
git add -u
git commit -m "sync app y db" >nul 2>&1

git push >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    echo  AVISO: El otro ordenador tiene cambios mas recientes.
    echo  Opciones:
    echo    [1] Quedarse con MI base de datos local
    echo    [2] Quedarse con la base de datos del OTRO ordenador
    echo.
    echo  Nota: los cambios de codigo (app.js, vistas, etc.) se
    echo  descargan igualmente en ambas opciones.
    echo.
    set /p OPC="Escribe 1 o 2 y pulsa Enter: "
    if "!OPC!"=="1" (
        git pull -X ours --no-edit
        git push
        echo  Se ha subido tu base de datos local y se ha actualizado el codigo.
    ) else (
        git pull -X theirs --no-edit
        git push
        echo  Se ha descargado la version remota.
        echo  Tu version anterior esta en organigrama_backup.db
    )
) else (
    git pull --no-edit >nul 2>&1
)

call npm install --silent 2>nul

echo.
echo  =============================================
echo  Listo. Abre Iniciar_Organigrama.bat
echo  =============================================
echo.
pause
