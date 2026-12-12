'use strict';

/**
 * Arranque del servidor Organigrama dentro de la app Android.
 *
 * El plugin @capawesome/capacitor-nodejs ejecuta este archivo con Node 24.
 * La base de datos y los respaldos se guardan en filesDir (app.datadir()),
 * que Android conserva al instalar una actualización de la APK.
 */

const fs = require('node:fs');
const { app } = require('bridge');

const DATA_DIR = app.datadir();
fs.mkdirSync(DATA_DIR, { recursive: true });

process.env.ORGANIGRAMA_DB = 'node';
process.env.ORGANIGRAMA_DATA_DIR = DATA_DIR;
process.env.ORGANIGRAMA_HOST = '127.0.0.1';
process.env.ORGANIGRAMA_PORT = '3000';

console.log('[organigrama] Node', process.version);
console.log('[organigrama] data dir:', DATA_DIR);

try {
    require('./app');
} catch (e) {
    console.error('[organigrama] No se pudo arrancar el servidor:', e);
    process.exit(1);
}
