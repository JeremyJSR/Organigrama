@echo off
setlocal EnableExtensions EnableDelayedExpansion

REM ============================================================
REM  Este .bat se copia a TEMP y se ejecuta desde alli para que
REM  Git pueda reemplazar el propio archivo sin romper la sesion.
REM ============================================================
if /I not "%~1"=="__update_child" (
    set "SELF_TMP=%TEMP%\Actualizar_Organigrama_%RANDOM%%RANDOM%.bat"
    copy /Y "%~f0" "!SELF_TMP!" >nul
    if errorlevel 1 (
        echo  [ERROR] No se pudo preparar la actualizacion.
        pause
        exit /b 1
    )
    call "!SELF_TMP!" __update_child "%~dp0"
    set "UPDATE_EXIT=!ERRORLEVEL!"
    del "!SELF_TMP!" >nul 2>&1
    exit /b !UPDATE_EXIT!
)

REM Carpeta real del proyecto (la paso el proceso padre)
cd /d "%~2"
title Actualizar Organigrama

echo.
echo  =============================================
echo    ACTUALIZAR ORGANIGRAMA DESDE GITHUB
echo  =============================================
echo.

where git >nul 2>&1
if errorlevel 1 (
    echo  [ERROR] Git no esta instalado o no esta en el PATH.
    pause
    exit /b 1
)

where node >nul 2>&1
if errorlevel 1 (
    echo  [ERROR] Node.js no esta instalado o no esta en el PATH.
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
REM  1) Cerrar la aplicacion si esta usando el puerto 3000
REM ============================================================
echo  [1/5] Comprobando si la aplicacion esta en marcha...
set "PID_APP="
for /f "tokens=5" %%P in ('netstat -ano ^| findstr /C:"LISTENING" ^| findstr /C:":3000 "') do set "PID_APP=%%P"

if defined PID_APP (
    echo        Cerrando la aplicacion en marcha ^(PID !PID_APP!^)...
    taskkill /PID !PID_APP! /F >nul 2>&1
    timeout /t 2 /nobreak >nul

    set "PID_APP="
    for /f "tokens=5" %%P in ('netstat -ano ^| findstr /C:"LISTENING" ^| findstr /C:":3000 "') do set "PID_APP=%%P"
    if defined PID_APP (
        echo.
        echo  [ERROR] No se pudo cerrar la aplicacion que usa el puerto 3000.
        echo          Cierrala manualmente y vuelve a ejecutar este archivo.
        echo          Asi evitamos copiar la base de datos mientras esta abierta.
        pause
        exit /b 1
    )
    echo        Aplicacion cerrada correctamente.
) else (
    echo        La aplicacion no estaba en marcha.
)

REM ============================================================
REM  2) Copia de seguridad FUERA del repositorio Git
REM ============================================================
echo.
echo  [2/5] Guardando copia de seguridad de los datos...
for /f %%D in ('powershell -NoProfile -Command "Get-Date -Format yyyy-MM-dd_HH-mm-ss"') do set "SELLO=%%D"
if not defined SELLO set "SELLO=%DATE:/=-%_%TIME::=-%"
set "SELLO=!SELLO: =0!"

set "BACKUP_ROOT=%USERPROFILE%\Organigrama_Respaldos"
set "BACKUP_DIR=!BACKUP_ROOT!\!SELLO!"
mkdir "!BACKUP_DIR!" >nul 2>&1
if not exist "!BACKUP_DIR!" (
    set "BACKUP_ROOT=%TEMP%\Organigrama_Respaldos"
    set "BACKUP_DIR=!BACKUP_ROOT!\!SELLO!"
    mkdir "!BACKUP_DIR!" >nul 2>&1
)
if not exist "!BACKUP_DIR!" (
    echo  [ERROR] No se pudo crear la carpeta de respaldo.
    echo          No se continua para no arriesgar los datos.
    pause
    exit /b 1
)

set "HAY_DB=0"
if exist "organigrama.db" (
    copy /Y "organigrama.db" "!BACKUP_DIR!\organigrama.db" >nul
    if not errorlevel 1 set "HAY_DB=1"
)
if exist "organigrama.db-wal" copy /Y "organigrama.db-wal" "!BACKUP_DIR!\organigrama.db-wal" >nul
if exist "organigrama.db-shm" copy /Y "organigrama.db-shm" "!BACKUP_DIR!\organigrama.db-shm" >nul

REM Cualquier otra base de datos local (*.db) del proyecto
for %%F in (*.db) do (
    if /I not "%%~nxF"=="organigrama.db" (
        copy /Y "%%F" "!BACKUP_DIR!\%%~nxF" >nul
        set "HAY_DB=1"
    )
)

REM Configuracion local, si existe (no se sube a Git)
if exist ".env" copy /Y ".env" "!BACKUP_DIR!\.env" >nul

REM Copias internas generadas por la propia aplicacion
if exist "respaldos" (
    robocopy "respaldos" "!BACKUP_DIR!\respaldos" /E /NFL /NDL /NJH /NJS /NP >nul
)

(
    echo Respaldo automatico de Organigrama
    echo Fecha: %DATE% %TIME%
    echo Carpeta de origen: %CD%
    echo.
    echo Contenido: organigrama.db, otras bases *.db, .env y la carpeta respaldos.
) > "!BACKUP_DIR!\LEEME.txt"

if "!HAY_DB!"=="0" (
    echo        [AVISO] No se encontro organigrama.db. Se continua sin datos previos.
) else (
    echo        Datos guardados en:
    echo        !BACKUP_DIR!
)

REM ============================================================
REM  3) Actualizacion limpia desde Git
REM ============================================================
echo.
echo  [3/5] Descargando la ultima version desde GitHub...
git fetch origin --prune
if errorlevel 1 (
    echo.
    echo  [ERROR] No se pudo conectar con GitHub.
    echo          Comprueba la conexion a Internet e intentalo de nuevo.
    goto :fin_error
)

REM Elimina restos no rastreados que puedan bloquear el update.
REM No toca nada ignorado por .gitignore (organigrama.db, respaldos, .env...).
git clean -fd >nul 2>&1

git reset --hard origin/main
if errorlevel 1 (
    echo.
    echo  [ERROR] No se pudo aplicar la actualizacion del codigo.
    goto :fin_error
)
git clean -fd >nul 2>&1

REM Seguridad extra: la base de datos local SIEMPRE gana.
REM Aunque Git hubiera traido un organigrama.db, lo restauramos.
if exist "!BACKUP_DIR!\organigrama.db" (
    copy /Y "!BACKUP_DIR!\organigrama.db" "organigrama.db" >nul
    if exist "!BACKUP_DIR!\organigrama.db-wal" copy /Y "!BACKUP_DIR!\organigrama.db-wal" "organigrama.db-wal" >nul
    if exist "!BACKUP_DIR!\organigrama.db-shm" copy /Y "!BACKUP_DIR!\organigrama.db-shm" "organigrama.db-shm" >nul
    echo        Base de datos local conservada sin cambios.
)

REM ============================================================
REM  4) Dependencias
REM ============================================================
echo.
echo  [4/5] Instalando/actualizando dependencias...
call npm install --no-audit --no-fund
if errorlevel 1 (
    echo.
    echo  [ERROR] Fallo "npm install".
    echo          Revisa tu conexion o reinstala Node.js.
    goto :fin_error
)

REM ============================================================
REM  5) Fin y arranque opcional
REM ============================================================
echo.
echo  [5/5] Actualizacion completada correctamente.
echo.
set "ARRANCAR=S"
set /p "ARRANCAR=  Quieres iniciar la aplicacion ahora? [S/n]: "
if /I "!ARRANCAR!"=="n" goto :fin_ok

if exist "Iniciar_Organigrama.bat" (
    start "Organigrama" "Iniciar_Organigrama.bat"
) else (
    echo  [AVISO] No se encontro Iniciar_Organigrama.bat.
    echo          Puedes arrancar manualmente con: node app.js
)

:fin_ok
echo.
echo  =============================================
echo   TODO LISTO
echo   URL: http://localhost:3000
echo   Respaldo de datos en:
echo   !BACKUP_DIR!
echo  =============================================
pause
exit /b 0

:fin_error
echo.
echo  =============================================
echo   LA ACTUALIZACION NO SE COMPLETO
echo   Tus datos siguen a salvo en:
echo   !BACKUP_DIR!
echo  =============================================
pause
exit /b 1
