# Organigrama

![Node.js](https://img.shields.io/badge/Node.js-24-339933?logo=node.js&logoColor=white)
![Express](https://img.shields.io/badge/Express-5-000000?logo=express&logoColor=white)
![SQLite](https://img.shields.io/badge/SQLite-local-003B57?logo=sqlite&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-portable-0078D4?logo=windows&logoColor=white)
![Android](https://img.shields.io/badge/Android-APK-3DDC84?logo=android&logoColor=white)

Organizador **local-first** para preparar las asignaciones semanales de la reunión
**Vida y Ministerio Cristianos**: participantes, capacidades, organigrama de la
semana, historial, copias de seguridad y exportación de las hojas S-89.

Todo funciona **sin conexión a internet** y sin cuentas ni servidores externos.
La misma aplicación Node/Express se ejecuta de tres formas: en desarrollo, como
carpeta portable para Windows y como APK para Android.

---

## Qué hace

- **Participantes y capacidades**: registro, edición, disponibilidad y notas.
- **Organigrama semanal**: asignación de participantes a cada parte de la reunión,
  con validaciones y avisos de duplicados.
- **Historial**: consulta por semana y por participante, con posibilidad de
  recuperar o corregir semanas anteriores.
- **Exportación S-89**: genera las hojas de la semana en PNG desde el navegador,
  sin depender de un CDN.
- **Copias de seguridad**: descarga, importación y restauración validada de la
  base de datos SQLite.
- **100 % local**: los datos se quedan en el equipo o en el teléfono.

## Arquitectura

Una sola base de código, tres entornos de ejecución:

```mermaid
flowchart TB
    UI["Interfaz web<br/>EJS + HTML + CSS + JavaScript vanilla"]

    subgraph Servidor["Servidor local · Node.js 24"]
        EXP["Express 5"]
        ADP["Adaptador lib/db.js"]
        DB[("SQLite<br/>organigrama.db")]
        EXP --> ADP --> DB
    end

    UI -->|"HTTP · 127.0.0.1:3000"| EXP

    subgraph Windows["Windows portable"]
        EXE["Organigrama.exe<br/>C# / WinForms"]
        NODE["runtime/node.exe<br/>Node 24 LTS"]
        EXE -->|arranca y supervisa| NODE
    end

    subgraph Android["Android"]
        CAP["Capacitor 8 + WebView"]
        RNODE["Node 24 embebido<br/>@capawesome/capacitor-nodejs"]
        CAP --> RNODE
    end

    NODE --> EXP
    RNODE --> EXP
```

| Entorno | Cómo se ejecuta | Dónde viven los datos |
|---|---|---|
| Desarrollo | `npm start` con el Node del sistema | junto a `app.js` (ignorado por Git) |
| Windows | `Organigrama.exe` + Node portátil | `%APPDATA%\Organigrama` |
| Android | WebView + Node embebido | almacenamiento privado de la app (`filesDir`) |

## Stack técnico

| Capa | Tecnología |
|---|---|
| Backend | Node.js 24, Express 5, EJS 5 |
| Base de datos | SQLite con SQL directo y un adaptador propio (`lib/db.js`) |
| Motor SQLite | `better-sqlite3` en desarrollo · `node:sqlite` en el paquete portable y en Android |
| Frontend | HTML, CSS y JavaScript vanilla, sin bundler ni SPA |
| Exportación PNG | html2canvas 1.4.1 incluido en `public/vendor/` |
| Escritorio | C# 5 sobre .NET Framework 4.8, WinForms `NotifyIcon`, compilado con `csc.exe` |
| Móvil | Capacitor 8.3.8, `@capawesome/capacitor-nodejs` 0.3.1, Java 21 |
| Build Android | Gradle 8.14.3, Android SDK 36, NDK 27, CMake 3.22.1 |
| Empaquetado | PowerShell 5.1, ZIP estándar y SHA-256 |
| Control de versiones | Git y GitHub |

**Decisiones deliberadas:** sin Electron, sin React/Vue, sin TypeScript, sin ORM,
sin Docker y sin pipeline de CI. La aplicación es pequeña y se mantiene con
JavaScript, SQL y unos pocos scripts de PowerShell.

## Estructura del repositorio

```text
.
├─ app.js                      # Servidor Express y lógica de la aplicación
├─ lib/db.js                   # Adaptador better-sqlite3 / node:sqlite
├─ views/                      # Plantillas EJS
├─ public/                     # CSS, JavaScript y vendor local
├─ desktop/
│  ├─ launcher/                # Lanzador C# (bandeja, instancia única, migración)
│  ├─ build.ps1                # Empaqueta la versión portable + ZIP + SHA-256
│  ├─ build-launcher.ps1       # Compila Organigrama.exe con csc.exe
│  ├─ make-icon.ps1            # Genera el icono multirresolución
│  ├─ icon.ico
│  └─ LEEME.txt                # Instrucciones para el usuario final
├─ mobile/
│  ├─ android/                 # Proyecto Android + Capacitor
│  ├─ www/                     # Pantalla de arranque y arranque de Node
│  ├─ sync-node.ps1            # Copia la app web al proyecto móvil
│  └─ build-release.ps1        # Compila y firma la APK
├─ Iniciar_Organigrama.bat     # Arranque rápido en Windows con Node instalado
├─ Actualizar_App.bat          # Actualización local desde Git
└─ package.json
```

Las carpetas `desktop/build/`, `desktop/dist/`, `mobile/android/app/build/` y
`mobile/keystore/` son artefactos locales y están excluidas del repositorio.

## Ejecutar en desarrollo

Requisitos:

- **Node.js 24 LTS** o superior.
- npm.
- En Windows, las herramientas de compilación que requiera `better-sqlite3` si
  no hay binario precompilado para tu versión de Node.

```bash
git clone https://github.com/JeremyJSR/Organigrama.git
cd Organigrama
npm install
npm start
```

Abre <http://localhost:3000/organigrama>. La ruta `/` redirige a `/organigrama`.

Por defecto se crea `organigrama.db` junto a `app.js`. Ese archivo **no se
versiona**: contiene datos reales de participantes.

### Variables de entorno útiles

| Variable | Por defecto | Para qué sirve |
|---|---|---|
| `ORGANIGRAMA_DATA_DIR` | carpeta de `app.js` | Cambiar la carpeta de la base y los respaldos |
| `ORGANIGRAMA_HOST` | `0.0.0.0` | Interfaz de escucha; usa `127.0.0.1` para limitarla al equipo |
| `ORGANIGRAMA_PORT` | `3000` | Puerto HTTP |
| `ORGANIGRAMA_DB` | `better` | `node` fuerza `node:sqlite` en lugar de `better-sqlite3` |
| `ORGANIGRAMA_EXIT_ON_STDIN_END` | desactivado | Apaga el servidor cuando el lanzador cierra su entrada estándar |

Ejemplo aislado para pruebas:

```powershell
$env:ORGANIGRAMA_DATA_DIR = "$env:TEMP\organigrama-pruebas"
$env:ORGANIGRAMA_DB = "node"
$env:ORGANIGRAMA_PORT = "3100"
npm start
```

## Descargar y usar

Las versiones listas para usar están en
[**GitHub Releases**](https://github.com/JeremyJSR/Organigrama/releases/latest).

### Windows portable

1. Descarga `Organigrama-1.0.0-win-x64.zip`.
2. Descomprímelo **completo** en una carpeta tuya: Escritorio, Documentos o un USB.
3. Ejecuta `Organigrama.exe`.

No hace falta instalar Node.js ni tener permisos de administrador. El lanzador:

- abre el navegador por defecto en `http://127.0.0.1:3000/organigrama`;
- muestra un icono en la bandeja del sistema con **Abrir** y **Salir**;
- guarda los datos en `%APPDATA%\Organigrama`;
- importa automáticamente un `organigrama.db` colocado junto al `.exe` en el
  primer arranque, sin borrar el original.

> **SmartScreen:** el ejecutable no está firmado con Authenticode. La primera vez
> Windows puede mostrar “Windows protegió tu PC”; usa **Más información →
> Ejecutar de todas formas**. El ZIP incluye un `LEEME.txt` con todos los detalles.

Verificación de integridad:

```powershell
Get-FileHash .\Organigrama-1.0.0-win-x64.zip -Algorithm SHA256
Get-Content .\Organigrama-1.0.0-win-x64.zip.sha256
```

### Android

1. Descarga `app-release.apk` desde Releases.
2. Permite la instalación desde esa fuente si Android lo solicita.
3. Instala y abre la app.

La APK es para **arm64-v8a** (la mayoría de teléfonos actuales) y Android 7.0 o
superior. Los datos se guardan en el almacenamiento privado de la app y se
conservan al instalar una actualización. **No desinstales** la app para
actualizarla: desinstalar borra la base de datos.

Para pasar los datos del PC al teléfono:

1. En el PC: **Copia de seguridad → Descargar**.
2. Pasa el `.db` al teléfono.
3. En la app: **Copia de seguridad → Restaurar copia**.

## Compilar los paquetes

### Windows portable

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\desktop\build.ps1 -Probar
```

El script descarga Node 24 LTS x64, verifica su SHA-256, instala solo las
dependencias de producción, compila el lanzador y genera:

```text
desktop\dist\Organigrama-1.0.0-win-x64\
desktop\dist\Organigrama-1.0.0-win-x64.zip
desktop\dist\Organigrama-1.0.0-win-x64.zip.sha256
```

Opciones útiles:

```powershell
# Cambiar la versión del paquete
powershell -ExecutionPolicy Bypass -File .\desktop\build.ps1 -Version 1.0.1

# Fijar una versión concreta de Node
powershell -ExecutionPolicy Bypass -File .\desktop\build.ps1 -NodeVersion v24.24.0
```

Requisitos: Windows 10/11 de 64 bits y el `csc.exe` que incluye .NET Framework
4.8. No se necesita Visual Studio.

### Android

Requisitos en el equipo de desarrollo:

- JDK 21.
- Android SDK con `platforms;android-36`, `ndk;27.0.12077973` y `cmake;3.22.1`.
- Un keystore propio para firmar la release.

```powershell
cd mobile
npm install
powershell -ExecutionPolicy Bypass -File .\build-release.ps1
```

La APK queda en:

```text
mobile\android\app\build\outputs\apk\release\app-release.apk
```

El keystore y sus contraseñas **no están en el repositorio**. Sin la misma firma
no se puede actualizar una APK instalada; guarda una copia segura de
`mobile/keystore/`.

## Datos, privacidad y copias

- No hay telemetría, cuentas, nube ni peticiones a servicios externos.
- En Windows el servidor escucha solo en `127.0.0.1`; en Android, el WebView
  habla con el Node embebido en `127.0.0.1:3000`.
- El repositorio ignora `organigrama.db`, `respaldos/`, `*.jks`, `*.keystore`,
  `keystore.properties` y todos los artefactos de compilación.
- La aplicación permite descargar la base completa y restaurarla con validación
  de integridad. Haz copias periódicas en otro medio.

## Estado del proyecto

Versión estable **1.0.0**:

- ✅ Aplicación web/escritorio con Node 24 + Express + SQLite.
- ✅ Paquete portable de Windows con lanzador C# y bandeja del sistema.
- ✅ APK de Android con Capacitor y Node embebido.
- ✅ Exportación S-89 a PNG sin conexión.
- ✅ Copias de seguridad y restauración.

Pendiente / posibles mejoras:

- Firma Authenticode del `.exe` para evitar el aviso de SmartScreen.
- Instalador para Windows (Inno Setup) además del ZIP portable.
- Pruebas automatizadas y pipeline de CI.
- Capturas de pantalla y datos de demostración para el repositorio.

## Autor

**Jeremy JSR** · [github.com/JeremyJSR](https://github.com/JeremyJSR)

Si encuentras un fallo o quieres proponer una mejora, abre un
[issue](https://github.com/JeremyJSR/Organigrama/issues).

## Licencia

© 2026 Jeremy JSR. Todos los derechos reservados.

El código se publica como muestra de portafolio técnico y las versiones binarias
se ofrecen a los beta testers para probar la aplicación. Para reutilizar el
código o distribuirlo, contacta con el autor.
