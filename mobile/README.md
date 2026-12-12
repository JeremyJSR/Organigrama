# App Android local — Organigrama

Esta carpeta contiene el proyecto Capacitor que ejecuta el servidor Node/Express
de Organigrama dentro del teléfono, sin PC ni internet.

La app de escritorio sigue funcionando igual: los cambios en `app.js` y las
vistas son compatibles y solo se activan las rutas de Android cuando el arranque
móvil define las variables de entorno correspondientes.

## Cómo funciona

- `@capawesome/capacitor-nodejs` arranca Node 24.5 en un hilo nativo.
- Node ejecuta `www/nodejs/index.js`, que inicia el mismo `app.js` del escritorio.
- Express escucha solo en `127.0.0.1:3000`.
- La pantalla de arranque (`www/index.html`) espera a `/health` y navega a
  `/organigrama`.
- SQLite usa `node:sqlite` en Android y `better-sqlite3` en escritorio
  (adaptador `lib/db.js`).
- La base y los respaldos viven en `app.datadir()` (`filesDir`), que Android
  conserva al instalar una actualización.
- El WebView no descarga archivos por sí solo: `MainActivity` añade un
  `DownloadListener` para los `.db` y una interfaz JS (`AndroidOrganigrama`)
  para guardar los PNG del exportador en la carpeta Descargas.

## Requisitos del PC

- JDK 21 en `%USERPROFILE%\.jdks` (por ejemplo `jdk-21.0.13.1+2`).
- Android SDK con `platforms;android-36`, `ndk;27.0.12077973` y `cmake;3.22.1`.
- Internet solo para el primer build (Gradle, Maven y el runtime Node).

## Compilar la APK release

```powershell
powershell -ExecutionPolicy Bypass -File .\build-release.ps1
```

El script:

1. Copia `app.js`, `lib`, `views` y `public` al proyecto Node del móvil.
2. Instala las dependencias de producción (`express` y `ejs`).
3. Ejecuta `npx cap sync android`.
4. Compila `assembleRelease` con la firma de `keystore/`.

La APK queda en:

```text
mobile/android/app/build/outputs/apk/release/app-release.apk
```

Para una compilación de depuración rápida existe `build-debug.ps1` (usa la
firma debug; no la instales encima de la release).

## Instalar y actualizar

```powershell
adb install -r mobile/android/app/build/outputs/apk/release/app-release.apk
adb shell am start -n com.jerem.organigrama/.MainActivity
```

Para publicar una actualización:

1. Sube `versionCode` y `versionName` en `mobile/android/app/build.gradle`.
2. Compila con `build-release.ps1`.
3. Instala con `adb install -r` (misma firma).

Los datos de la app se conservan. **No desinstales** la app para actualizarla:
desinstalar borra la base de datos.

## Primera puesta en marcha

La app empieza con la base vacía. Para cargar los datos actuales:

1. En el PC, entra en **Copia de seguridad** y descarga el respaldo `.db`.
2. Pasa el archivo al teléfono (cable, Drive, etc.).
3. En la app, abre **Copia de seguridad → Restaurar copia**.
4. Selecciona el `.db` y confirma. La app valida la copia, guarda un respaldo
   interno de la base actual y aplica la restauración.

## Firma: no perder el keystore

La actualización de una APK exige la **misma firma**. El keystore está en:

```text
mobile/keystore/organigrama-release.jks
mobile/keystore/keystore.properties
```

Ambos están excluidos de git. Haz una copia de seguridad de esa carpeta y de la
contraseña. Si se pierden, no se podrá instalar una actualización encima sin
desinstalar antes (y perder los datos).

## Dónde están los datos

```text
/data/data/com.jerem.organigrama/files/organigrama.db
/data/data/com.jerem.organigrama/files/respaldos/
```

El plugin borra y recopia `files/capawesome_nodejs/nodejs-project` en cada
actualización. Por eso la base **nunca** se guarda dentro del proyecto Node.

## Notas

- Solo puede haber **una copia de la app** usando el puerto `3000` en el mismo
  teléfono. Si tuviste instalado el antiguo PoC (`com.jerem.organigrama.poc`),
  desinstálalo antes de usar esta app; si no, la app real se conecta al servidor
  del PoC y muestra `No encontrado`.
- El puerto local es fijo (`3000`) para que el origen de `localStorage` sea
  estable entre arranques y actualizaciones.
- La copia automática en la nube de Android está desactivada
  (`android:allowBackup="false"`): los datos solo salen del teléfono cuando tú
  descargas un respaldo `.db`.
- La APK se compila solo para `arm64-v8a` (el Motorola Edge 60 Fusion y la
  mayoría de teléfonos actuales).
- En `127.0.0.1` Capacitor no inyecta su bridge JS; sus eventos de ciclo de vida
  pueden dejar un aviso `triggerEvent` en `adb logcat`. No afecta a la app:
  las descargas se resuelven con código nativo propio.
- Los registros del servidor Node se ven con:

```powershell
adb logcat -s NodejsPlugin
```
