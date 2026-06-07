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
    pause & exit /b
)

REM Copia de seguridad antes de tocar nada
echo  Guardando copia de seguridad local...
copy /Y organigrama.db organigrama_backup.db >nul
echo  Copia guardada como organigrama_backup.db
echo.

REM Subir base de datos local
echo  Subiendo tu base de datos...
git add organigrama.db
git commit -m "sync db" >nul 2>&1

git push >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    echo  AVISO: El otro ordenador tiene cambios mas recientes.
    echo  Opciones:
    echo    [1] Quedarse con MI version local
    echo    [2] Quedarse con la version del OTRO ordenador
    echo.
    set /p OPC="Escribe 1 o 2 y pulsa Enter: "
    if "!OPC!"=="1" (
        git push --force
        echo  Se ha subido tu version.
    ) else (
        git pull -X theirs --no-edit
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
