'use strict';

/**
 * Adaptador mínimo de SQLite.
 *
 * - Escritorio: better-sqlite3 (comportamiento actual, sin cambios).
 * - Android: node:sqlite, porque better-sqlite3 necesita un binario nativo
 *   que no existe para el runtime Node del móvil.
 *
 * El modo se elige con la variable de entorno ORGANIGRAMA_DB=node. Si no se
 * define, se usa better-sqlite3 para no alterar la app de escritorio.
 */

const fs = require('fs');

const MODO = process.env.ORGANIGRAMA_DB === 'node' ? 'node' : 'better';
let modoActivo = MODO;

class BaseDatosNode {
    constructor(ruta, opciones = {}) {
        const { DatabaseSync } = require('node:sqlite');
        if (opciones.fileMustExist && !fs.existsSync(ruta)) {
            throw new Error(`La base de datos no existe: ${ruta}`);
        }
        this._db = new DatabaseSync(ruta, {
            readOnly: !!opciones.readonly,
            // better-sqlite3 no activa las claves foráneas por defecto.
            // Mantenemos el mismo comportamiento en el móvil.
            enableForeignKeyConstraints: false
        });
    }

    prepare(sql) {
        return this._db.prepare(sql);
    }

    exec(sql) {
        return this._db.exec(sql);
    }

    close() {
        return this._db.close();
    }

    /**
     * Compatibilidad con better-sqlite3:
     *   db.pragma('integrity_check', { simple: true })
     * node:sqlite no tiene .pragma(), así que se emula con una consulta.
     */
    pragma(sql, opciones = {}) {
        const filas = this._db.prepare(`PRAGMA ${sql}`).all();
        if (opciones.simple) {
            if (!filas.length) return undefined;
            return filas[0][Object.keys(filas[0])[0]];
        }
        return filas;
    }

    backup(destino) {
        const { backup } = require('node:sqlite');
        return backup(this._db, destino);
    }
}

function abrirBaseDeDatos(ruta, opciones = {}) {
    if (MODO === 'node') {
        return new BaseDatosNode(ruta, opciones);
    }
    try {
        const Database = require('better-sqlite3');
        return new Database(ruta, opciones);
    } catch (error) {
        // La distribución portable no incluye better-sqlite3 (módulo nativo):
        // usamos node:sqlite, ya probado en la versión móvil.
        if (error && error.code === 'MODULE_NOT_FOUND') {
            modoActivo = 'node';
            return new BaseDatosNode(ruta, opciones);
        }
        throw error;
    }
}

function modoActivoActual() {
    return modoActivo === 'node' ? 'node:sqlite' : 'better-sqlite3';
}

module.exports = { abrirBaseDeDatos, MODO, modoActivoActual };
