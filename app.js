const express = require('express');
const { abrirBaseDeDatos, modoActivoActual } = require('./lib/db');
const path = require('path');
const fs = require('fs');
const app = express();

// En desarrollo se usan las rutas de siempre (junto a app.js). El lanzador de
// la versión portable define ORGANIGRAMA_DATA_DIR=%APPDATA%\Organigrama para
// que los datos sobrevivan a las actualizaciones y a mover la carpeta.
const DATA_DIR = process.env.ORGANIGRAMA_DATA_DIR || __dirname;
const DB_PATH = path.join(DATA_DIR, 'organigrama.db');
const DIR_RESPALDOS = path.join(DATA_DIR, 'respaldos');
fs.mkdirSync(DATA_DIR, { recursive: true });
fs.mkdirSync(DIR_RESPALDOS, { recursive: true });

let db = abrirBaseDeDatos(DB_PATH);

app.set('views', path.join(__dirname, 'views'));
app.set('view engine', 'ejs');
app.use(express.static(path.join(__dirname, 'public')));

// Comprobación de vida para el lanzador.
app.get('/health', (req, res) => res.json({
    ok: true,
    app: 'organigrama',
    pid: process.pid,
    node: process.version,
    db: DB_PATH,
    sqlite: modoActivoActual(),
    tz: (() => {
        try { return Intl.DateTimeFormat().resolvedOptions().timeZone; }
        catch (e) { return null; }
    })(),
    offset: new Date().getTimezoneOffset()
}));
app.get('/', (req, res) => res.redirect('/organigrama'));
// Límite ampliado para poder recibir la base de datos codificada en base64.
app.use(express.urlencoded({ extended: true, limit: '30mb' }));

// Mientras se restaura una copia, la base de datos se cierra unos instantes.
let restaurando = false;
app.use((req, res, next) => {
    if (!restaurando) return next();
    res.status(503).send('Restauración de copia en curso. Recarga en unos segundos.');
});

// ── BASE DE DATOS ─────────────────────────────────────────────────────────────
function prepararBaseDeDatos() {
db.exec(`
  CREATE TABLE IF NOT EXISTS participantes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    nombre TEXT NOT NULL,
    sexo TEXT,
    rango TEXT,
    notas TEXT,
    disponible INTEGER DEFAULT 1
  );
  CREATE TABLE IF NOT EXISTS capacidades (
    participante_id INTEGER,
    asignacion TEXT,
    aprobado INTEGER DEFAULT 0,
    FOREIGN KEY(participante_id) REFERENCES participantes(id)
  );
  CREATE TABLE IF NOT EXISTS historico (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    participante_id INTEGER,
    asignacion_tipo TEXT,
    fecha DATE,
    FOREIGN KEY(participante_id) REFERENCES participantes(id)
  );
  CREATE TABLE IF NOT EXISTS organigramas (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    fecha DATE UNIQUE NOT NULL,
    datos TEXT NOT NULL
  );
`);

// Migraciones
const colsP = db.prepare('PRAGMA table_info(participantes)').all().map(c => c.name);
if (!colsP.includes('disponible')) db.exec('ALTER TABLE participantes ADD COLUMN disponible INTEGER DEFAULT 1');
if (!colsP.includes('notas'))      db.exec('ALTER TABLE participantes ADD COLUMN notas TEXT');
db.exec('UPDATE participantes SET disponible = 1 WHERE disponible IS NULL');
db.exec(`UPDATE capacidades SET asignacion = 'Lector del Libro'     WHERE asignacion = 'Lector Estudio'`);
db.exec(`UPDATE capacidades SET asignacion = 'Discurso Estudiantil' WHERE asignacion = 'Discurso Estudiante'`);
db.exec(`UPDATE historico SET asignacion_tipo = 'Lector del Libro'     WHERE asignacion_tipo = 'Lector Estudio'`);
db.exec(`UPDATE historico SET asignacion_tipo = 'Discurso Estudiantil' WHERE asignacion_tipo = 'Discurso Estudiante'`);

// Migración: renombrar tipos SMM al nombre oficial
db.exec(`UPDATE historico SET asignacion_tipo = REPLACE(asignacion_tipo, 'Primera Conversación - ', 'Empecemos conversaciones - ') WHERE asignacion_tipo LIKE 'Primera Conversación - %'`);
db.exec(`UPDATE historico SET asignacion_tipo = REPLACE(asignacion_tipo, 'Haga Revisitas - ', 'Hagamos revisitas - ')           WHERE asignacion_tipo LIKE 'Haga Revisitas - %'`);
db.exec(`UPDATE historico SET asignacion_tipo = REPLACE(asignacion_tipo, 'Haga Discípulos - ', 'Hagamos discípulos - ')         WHERE asignacion_tipo LIKE 'Haga Discípulos - %'`);
db.exec(`UPDATE historico SET asignacion_tipo = REPLACE(asignacion_tipo, 'Explique sus creencias - ', 'Expliquemos nuestras creencias - ') WHERE asignacion_tipo LIKE 'Explique sus creencias - %'`);
}

prepararBaseDeDatos();

const ASIGNACIONES = [
    "Presidencia", "Oración", "Tesoros de la Biblia", "Busquemos Perlas",
    "Lectura Biblia", "Seamos Mejores Maestros", "¿Qué dirías?", "Discurso Estudiantil",
    "Nuestra Vida Cristiana", "Estudio Bíblico", "Lector del Libro"
];

// ── HELPERS ───────────────────────────────────────────────────────────────────
const capitalizar = str => str.trim().replace(/\s+/g, ' ')
    .split(' ').map(w => w.charAt(0).toUpperCase() + w.slice(1).toLowerCase()).join(' ');

function diasDesde(fecha) {
    if (!fecha) return null;
    return Math.floor((Date.now() - new Date(fecha).getTime()) / 86400000);
}

function etiquetaTiempo(fecha) {
    if (!fecha) return 'Sin historial';
    const dias = diasDesde(fecha);
    if (dias < 0)  return `Reciente (${fecha})`;
    if (dias === 0) return 'Hoy';
    if (dias === 1) return 'Hace 1 día';
    return `Hace ${dias} días`;
}

// ── COPIAS DE SEGURIDAD ───────────────────────────────────────────────────────
const dosDigitos = n => String(n).padStart(2, '0');

function fechaHoy() {
    const d = new Date();
    return `${d.getFullYear()}-${dosDigitos(d.getMonth() + 1)}-${dosDigitos(d.getDate())}`;
}

function selloHora() {
    const d = new Date();
    return `${fechaHoy()}_${dosDigitos(d.getHours())}-${dosDigitos(d.getMinutes())}-${dosDigitos(d.getSeconds())}`;
}

function tamanoTexto(bytes) {
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

// Solo se permite descargar archivos .db que estén dentro de respaldos/.
function rutaRespaldoSegura(nombre) {
    const limpio = path.basename(String(nombre || ''));
    if (!limpio || limpio !== nombre || !limpio.endsWith('.db') || limpio.startsWith('tmp-')) return null;
    const ruta = path.join(DIR_RESPALDOS, limpio);
    return fs.existsSync(ruta) ? ruta : null;
}

function listarRespaldos() {
    return fs.readdirSync(DIR_RESPALDOS)
        .filter(n => n.endsWith('.db') && !n.startsWith('tmp-'))
        .map(nombre => {
            const st = fs.statSync(path.join(DIR_RESPALDOS, nombre));
            return {
                nombre,
                bytes: st.size,
                tamano: tamanoTexto(st.size),
                fecha: st.mtime.toLocaleString('es-ES', {
                    day: '2-digit', month: '2-digit', year: 'numeric',
                    hour: '2-digit', minute: '2-digit'
                })
            };
        })
        .sort((a, b) => b.nombre.localeCompare(a.nombre))
        .slice(0, 12);
}

// Comprueba que el archivo sea una base SQLite íntegra y con las tablas de la app.
function validarCopiaSQLite(ruta) {
    const cabecera = Buffer.alloc(16);
    const fd = fs.openSync(ruta, 'r');
    try {
        fs.readSync(fd, cabecera, 0, 16, 0);
    } finally {
        fs.closeSync(fd);
    }
    if (cabecera.toString('latin1') !== 'SQLite format 3\u0000') {
        throw new Error('El archivo no es una base de datos SQLite válida.');
    }

    let prueba;
    try {
        prueba = abrirBaseDeDatos(ruta, { readonly: true, fileMustExist: true });
    } catch (e) {
        throw new Error('No se pudo abrir el archivo como base de datos: ' + e.message);
    }

    try {
        const integridad = prueba.pragma('integrity_check', { simple: true });
        if (integridad !== 'ok') {
            throw new Error('La copia está dañada (resultado de integridad: ' + integridad + ').');
        }

        const tablas = new Set(
            prueba.prepare("SELECT name FROM sqlite_master WHERE type = 'table'").all().map(t => t.name)
        );
        const requeridas = ['participantes', 'capacidades', 'historico', 'organigramas'];
        const faltan = requeridas.filter(t => !tablas.has(t));
        if (faltan.length) {
            throw new Error('La copia no corresponde a esta aplicación (faltan tablas: ' + faltan.join(', ') + ').');
        }

        const columnas = t => new Set(prueba.prepare(`PRAGMA table_info(${t})`).all().map(c => c.name));
        const esperadas = {
            participantes: ['nombre'],
            capacidades: ['participante_id', 'asignacion', 'aprobado'],
            historico: ['participante_id', 'asignacion_tipo', 'fecha'],
            organigramas: ['fecha', 'datos']
        };
        for (const [tabla, cols] of Object.entries(esperadas)) {
            const actuales = columnas(tabla);
            const faltanCols = cols.filter(c => !actuales.has(c));
            if (faltanCols.length) {
                throw new Error(`La tabla "${tabla}" no tiene las columnas esperadas: ${faltanCols.join(', ')}.`);
            }
        }
    } finally {
        prueba.close();
    }
}

async function crearRespaldoInterno(prefijo) {
    const nombre = `${prefijo}_${selloHora()}.db`;
    const destino = path.join(DIR_RESPALDOS, nombre);
    await db.backup(destino);
    return nombre;
}

function reabrirBaseDeDatos() {
    db = abrirBaseDeDatos(DB_PATH);
    prepararBaseDeDatos();
    // Comprobación rápida de que la base responde.
    db.prepare('SELECT COUNT(*) AS c FROM participantes').get();
}

function candidatos(asignacion, { soloHombres = false, soloNombrados = false, historicoLike = false } = {}) {
    let where = `p.disponible = 1 AND c.aprobado = 1 AND c.asignacion = ?`;
    if (soloHombres)   where += ` AND p.sexo = 'H'`;
    if (soloNombrados) where += ` AND p.rango = 'Nombrado'`;
    // Algunas asignaciones se guardan en el histórico con sufijo (p. ej. "¿Qué dirías? - Discursante").
    // En esos casos hay que buscar por prefijo para poder mostrar la última participación.
    const opHistorico    = historicoLike ? 'LIKE' : '=';
    const valorHistorico = historicoLike ? `${asignacion}%` : asignacion;
    const rows = db.prepare(`
        SELECT p.id, p.nombre, MAX(h.fecha) as ultima
        FROM participantes p
        JOIN capacidades c ON c.participante_id = p.id
        LEFT JOIN historico h ON h.participante_id = p.id AND h.asignacion_tipo ${opHistorico} ?
        WHERE ${where}
        GROUP BY p.id
        ORDER BY ultima ASC, p.nombre ASC
    `).all(valorHistorico, asignacion);
    return rows.map(r => ({ ...r, tiempoStr: etiquetaTiempo(r.ultima), ultimaFecha: r.ultima || null }));
}

function smmPorTipo(tipo) {
    const soloHombres = tipo === 'Discurso' || tipo === 'Expliquemos nuestras creencias (Discurso)';
    const filtroSexo  = soloHombres ? `AND p.sexo = 'H'` : '';
    // La última participación se mide sobre CUALQUIER parte SMM (discursante o ayudante)
    // así no se repite a nadie en partes distintas la misma semana
    const rows = db.prepare(`
        SELECT p.id, p.nombre, MAX(h.fecha) as ultima
        FROM participantes p
        JOIN capacidades c ON c.participante_id = p.id AND c.asignacion = 'Seamos Mejores Maestros' AND c.aprobado = 1
        LEFT JOIN historico h ON h.participante_id = p.id
            AND (h.asignacion_tipo LIKE '% - Discursante' OR h.asignacion_tipo LIKE '% - Ayudante')
        WHERE p.disponible = 1 ${filtroSexo}
        GROUP BY p.id
        ORDER BY ultima ASC, p.nombre ASC
    `).all();
    return rows.map(r => ({ ...r, tiempoStr: etiquetaTiempo(r.ultima) }));
}

function candidatosSMM(tipo) {
    // "¿Qué dirías?" tiene su propia capacidad y su histórico se guarda como
    // "¿Qué dirías? - Discursante", por eso se busca por prefijo.
    if (tipo === '¿Qué dirías?') {
        return candidatos('¿Qué dirías?', { soloHombres: true, soloNombrados: true, historicoLike: true });
    }
    return smmPorTipo(tipo);
}

function getNombreById(id) {
    if (!id) return null;
    const p = db.prepare('SELECT nombre FROM participantes WHERE id = ?').get(id);
    return p ? p.nombre : null;
}

// Guarda/actualiza historico para una fecha (borra los anteriores de esa fecha primero)
function guardarHistorico(fecha, body) {
    db.prepare('DELETE FROM historico WHERE fecha = ?').run(fecha);
    const ins = db.prepare('INSERT INTO historico (participante_id, asignacion_tipo, fecha) VALUES (?, ?, ?)');
    const add = (id, tipo) => { if (id) ins.run(id, tipo, fecha); };

    add(body.presidencia,       'Presidencia');
    add(body.oracion,           'Oración');
    add(body.tesoros_orador,    'Tesoros de la Biblia');
    add(body.busquemos,         'Busquemos Perlas');
    add(body.lecturaB,          'Lectura Biblia');
    add(body.nvc1_orador,       'Nuestra Vida Cristiana');
    add(body.nvc2_orador,       'Nuestra Vida Cristiana');
    if (body._esSC) {
        // El nombre del superintendente es un invitado, no siempre está en la
        // tabla de participantes. Si existe con ese nombre, se registra igual.
        const nombreSC = String(body.sc_nombre || '').trim();
        if (nombreSC) {
            const p = db.prepare('SELECT id FROM participantes WHERE LOWER(nombre) = LOWER(?)').get(nombreSC);
            if (p) ins.run(p.id, body.sc_titulo || 'Discurso de servicio (30 min)', fecha);
        }
    } else {
        add(body.estudio_conductor, 'Estudio Bíblico');
        add(body.estudio_lector,    'Lector del Libro');
    }
    add(body.oracion_final,     'Oración');
    for (let i = 0; i < 4; i++) {
        let tipo = body[`smm_tipo_${i}`];
        const modalidad = body[`smm_modalidad_${i}`];
        if (tipo === 'Expliquemos nuestras creencias' && modalidad) tipo = `${tipo} (${modalidad})`;
        const disc = body[`smm_disc_${i}`];
        const ayud = body[`smm_ayud_${i}`];
        if (tipo) { add(disc, `${tipo} - Discursante`); add(ayud, `${tipo} - Ayudante`); }
    }
}

const TIPOS_SMM    = ['Empecemos conversaciones','Hagamos revisitas','Hagamos discípulos','Discurso','Expliquemos nuestras creencias','¿Qué dirías?'];
const DEFAULTS_SMM = ['Empecemos conversaciones','Hagamos revisitas','Hagamos discípulos','Discurso'];

function datosOrganigrama(editData = null) {
    const tiposSlots = [0, 1, 2, 3].map(i => {
        const tipo = (editData && editData[`smm_tipo_${i}`]) || DEFAULTS_SMM[i];
        const modalidad = editData && editData[`smm_modalidad_${i}`];
        return tipo === 'Expliquemos nuestras creencias' && modalidad ? `${tipo} (${modalidad})` : tipo;
    });
    return {
        presidencia:  candidatos('Presidencia',          { soloHombres: true, soloNombrados: true }),
        oracion:      candidatos('Oración',              { soloHombres: true }),
        tesoros:      candidatos('Tesoros de la Biblia', { soloHombres: true, soloNombrados: true }),
        busquemos:    candidatos('Busquemos Perlas',     { soloHombres: true, soloNombrados: true }),
        lecturaB:     candidatos('Lectura Biblia',       { soloHombres: true }),
        smmCandidatos: tiposSlots.map(t => candidatosSMM(t)),
        tiposSMM:     TIPOS_SMM,
        defaultsSMM:  DEFAULTS_SMM,
        nvc:          candidatos('Nuestra Vida Cristiana',{ soloHombres: true, soloNombrados: true }),
        estudioC:     candidatos('Estudio Bíblico',      { soloHombres: true, soloNombrados: true }),
        lectorLibro:  candidatos('Lector del Libro',     { soloHombres: true }),
        editData,
    };
}

// ── PARTICIPANTES ─────────────────────────────────────────────────────────────
app.get('/usuarios', (req, res) => {
    res.render('usuarios', { asignaciones: ASIGNACIONES, guardado: req.query.ok === '1', duplicado: req.query.duplicado === '1' });
});

app.post('/usuarios/nuevo', (req, res) => {
    const { nombre, sexo, nombrado, notas, capacidades } = req.body;
    const rango = nombrado ? 'Nombrado' : null;
    const nombreFinal = capitalizar(nombre);
    const existe = db.prepare('SELECT id FROM participantes WHERE LOWER(nombre) = LOWER(?)').get(nombreFinal);
    if (existe) return res.redirect('/usuarios?duplicado=1');

    const info = db.prepare(
        'INSERT INTO participantes (nombre, sexo, rango, notas, disponible) VALUES (?, ?, ?, ?, 1)'
    ).run(nombreFinal, sexo, rango, notas || null);

    const userId = info.lastInsertRowid;
    const stmt = db.prepare('INSERT INTO capacidades (participante_id, asignacion, aprobado) VALUES (?, ?, ?)');
    ASIGNACIONES.forEach(asig => {
        stmt.run(userId, asig, capacidades && capacidades.includes(asig) ? 1 : 0);
    });
    res.redirect('/usuarios?ok=1');
});

app.get('/participantes', (req, res) => {
    const disponibles   = db.prepare('SELECT * FROM participantes WHERE disponible = 1 ORDER BY nombre').all();
    const noDisponibles = db.prepare('SELECT * FROM participantes WHERE disponible = 0 ORDER BY nombre').all();
    const getCaps = id => db.prepare(
        'SELECT asignacion FROM capacidades WHERE participante_id = ? AND aprobado = 1'
    ).all(id).map(r => r.asignacion);
    res.render('participantes', { disponibles, noDisponibles, getCaps });
});

app.post('/participantes/borrar/:id', (req, res) => {
    db.prepare('DELETE FROM capacidades WHERE participante_id = ?').run(req.params.id);
    db.prepare('DELETE FROM historico WHERE participante_id = ?').run(req.params.id);
    db.prepare('DELETE FROM participantes WHERE id = ?').run(req.params.id);
    res.json({ ok: true });
});

app.post('/participantes/disponibilidad/:id', (req, res) => {
    const user = db.prepare('SELECT disponible FROM participantes WHERE id = ?').get(req.params.id);
    const nuevoEstado = user.disponible === 1 ? 0 : 1;
    db.prepare('UPDATE participantes SET disponible = ? WHERE id = ?').run(nuevoEstado, req.params.id);
    res.json({ ok: true, disponible: nuevoEstado });
});

app.get('/participantes/editar/:id', (req, res) => {
    const participante = db.prepare('SELECT * FROM participantes WHERE id = ?').get(req.params.id);
    const capAprobadas = db.prepare('SELECT asignacion FROM capacidades WHERE participante_id = ? AND aprobado = 1')
        .all(req.params.id).map(c => c.asignacion);
    res.render('editar', { participante, capAprobadas, asignaciones: ASIGNACIONES });
});

app.post('/participantes/editar/:id', (req, res) => {
    const { nombre, sexo, nombrado, notas, capacidades } = req.body;
    const rango = nombrado ? 'Nombrado' : null;
    db.prepare('UPDATE participantes SET nombre = ?, sexo = ?, rango = ?, notas = ? WHERE id = ?')
        .run(capitalizar(nombre), sexo, rango, notas || null, req.params.id);
    db.prepare('DELETE FROM capacidades WHERE participante_id = ?').run(req.params.id);
    const stmt = db.prepare('INSERT INTO capacidades (participante_id, asignacion, aprobado) VALUES (?, ?, ?)');
    ASIGNACIONES.forEach(asig => {
        stmt.run(req.params.id, asig, capacidades && capacidades.includes(asig) ? 1 : 0);
    });
    res.redirect('/participantes');
});

// ── ORGANIGRAMA ───────────────────────────────────────────────────────────────
app.get('/organigrama', (req, res) => {
    res.render('organigrama', { guardado: req.query.ok === '1', modoEdicion: false, ...datosOrganigrama() });
});

app.post('/organigrama/guardar', (req, res) => {
    const fecha = req.body.fecha;
    if (!fecha) return res.redirect('/organigrama?error=1');

    const datos = { ...req.body };
    const visitaSC = datos._esSC === '1' || datos._esSC === 'on' || datos._esSC === true;

    if (visitaSC) {
        // Visita del Superintendente de Circuito: reemplaza al Estudio Bíblico.
        datos._esSC      = true;
        datos.sc_titulo  = String(datos.sc_titulo || '').trim() || 'Discurso de servicio (30 min)';
        datos.sc_nombre  = String(datos.sc_nombre || '').trim();
        delete datos.estudio_conductor;
        delete datos.estudio_lector;
    } else {
        delete datos._esSC;
        delete datos.sc_titulo;
        delete datos.sc_nombre;
    }

    // Upsert en organigramas
    db.prepare(`INSERT INTO organigramas (fecha, datos) VALUES (?, ?)
                ON CONFLICT(fecha) DO UPDATE SET datos = excluded.datos`)
        .run(fecha, JSON.stringify(datos));
    guardarHistorico(fecha, datos);
    res.redirect('/organigrama?ok=1');
});

// ── HISTORIAL ─────────────────────────────────────────────────────────────────
app.get('/historial', (req, res) => {
    const semanas = db.prepare('SELECT * FROM organigramas ORDER BY fecha DESC').all().map(s => {
        const d = JSON.parse(s.datos);
        const nom = id => getNombreById(id);
        const partes = [];
        if (d.presidencia)       partes.push({ sec: '', label: 'Presidencia', val: nom(d.presidencia) });
        if (d.oracion)           partes.push({ sec: '', label: 'Oración', val: nom(d.oracion) });
        if (d.tesoros_orador)    partes.push({ sec: 'tesoros', label: d.tesoros_titulo ? `Tesoros — "${d.tesoros_titulo}"` : 'Tesoros', val: nom(d.tesoros_orador) });
        if (d.busquemos)         partes.push({ sec: 'tesoros', label: 'Busquemos Perlas', val: nom(d.busquemos) });
        if (d.lecturaB)          partes.push({ sec: 'tesoros', label: 'Lectura Biblia', val: nom(d.lecturaB) });
        for (let i = 0; i < 4; i++) {
            const tipo = d[`smm_tipo_${i}`];
            const disc = nom(d[`smm_disc_${i}`]);
            const ayud = nom(d[`smm_ayud_${i}`]);
            if (disc) partes.push({ sec: 'smm', label: tipo, val: disc, sub: ayud || null });
        }
        if (d.nvc1_orador)         partes.push({ sec: 'nvc', label: d.nvc1_titulo ? `NVC — "${d.nvc1_titulo}"` : 'NVC 1', val: nom(d.nvc1_orador) });
        if (d.nvc2_orador)         partes.push({ sec: 'nvc', label: d.nvc2_titulo ? `NVC — "${d.nvc2_titulo}"` : 'NVC 2', val: nom(d.nvc2_orador) });
        // Visita del SC: su discurso sustituye al Estudio Bíblico. Se acepta
        // también el formato antiguo, que solo guardaba el nombre.
        const visitaSC = d._esSC || (d.sc_nombre && String(d.sc_nombre).trim());
        if (visitaSC) {
            partes.push({
                sec: 'nvc',
                label: d.sc_titulo || 'Discurso de servicio (30 min)',
                val: d.sc_nombre || 'Superintendente de circuito'
            });
        } else if (d.estudio_conductor) {
            partes.push({ sec: 'nvc', label: 'Estudio Bíblico', val: nom(d.estudio_conductor), sub: nom(d.estudio_lector) || null });
        }
        if (d.oracion_final)       partes.push({ sec: 'nvc', label: 'Oración final', val: nom(d.oracion_final) });
        return { fecha: s.fecha, partes };
    });
    res.render('historial', { semanas, error_fecha: req.query.error_fecha || null });
});

// Historial personal de un participante
app.get('/participantes/historial/:id', (req, res) => {
    const participante = db.prepare('SELECT * FROM participantes WHERE id = ?').get(req.params.id);
    if (!participante) return res.redirect('/participantes');
    const historial = db.prepare(
        'SELECT * FROM historico WHERE participante_id = ? ORDER BY fecha DESC'
    ).all(req.params.id);
    res.render('historial_participante', { participante, historial });
});

app.get('/historial/editar/:fecha', (req, res) => {
    const semana = db.prepare('SELECT * FROM organigramas WHERE fecha = ?').get(req.params.fecha);
    if (!semana) return res.redirect('/historial');
    const editData = JSON.parse(semana.datos);
    res.render('organigrama', { guardado: false, modoEdicion: true, ...datosOrganigrama(editData) });
});

// Cambiar fecha de un organigrama guardado
app.post('/historial/cambiar-fecha', (req, res) => {
    const { fecha_antigua, fecha_nueva } = req.body;
    if (!fecha_nueva) return res.redirect('/historial');
    const conflicto = db.prepare('SELECT id FROM organigramas WHERE fecha = ?').get(fecha_nueva);
    if (conflicto) return res.redirect(`/historial?error_fecha=${fecha_nueva}`);
    db.prepare('UPDATE organigramas SET fecha = ? WHERE fecha = ?').run(fecha_nueva, fecha_antigua);
    db.prepare('UPDATE historico SET fecha = ? WHERE fecha = ?').run(fecha_nueva, fecha_antigua);
    res.redirect('/historial?fecha_ok=1');
});

// Borrar un organigrama completo
app.post('/historial/borrar/:fecha', (req, res) => {
    db.prepare('DELETE FROM historico WHERE fecha = ?').run(req.params.fecha);
    db.prepare('DELETE FROM organigramas WHERE fecha = ?').run(req.params.fecha);
    res.redirect('/historial');
});

// Exportar hojas S-89 de una semana
app.get('/exportar/:fecha', (req, res) => {
    const semana = db.prepare('SELECT * FROM organigramas WHERE fecha = ?').get(req.params.fecha);
    if (!semana) return res.redirect('/historial');
    const d = JSON.parse(semana.datos);
    const nom = id => getNombreById(id);

    const fecha = req.params.fecha;
    const [anio, mes, dia] = fecha.split('-');
    const fechaStr = `${dia}/${mes}/${anio}`;

    // Generar slips solo para partes estudiantiles
    // Numeración oficial: Lectura = 3, SMM empieza en 4
    const slips = [];
    if (d.lecturaB) {
        slips.push({ nombre: nom(d.lecturaB), ayudante: '', num: '3' });
    }
    let numSMM = 4;
    for (let i = 0; i < 4; i++) {
        const tipo = d[`smm_tipo_${i}`];
        const disc = nom(d[`smm_disc_${i}`]);
        const ayud = nom(d[`smm_ayud_${i}`]);
        const noAplica = d._na3 && i === 3;
        if (disc && tipo && !noAplica) {
            slips.push({ nombre: disc, ayudante: ayud || '', num: String(numSMM++) });
        }
    }
    res.render('exportar', { fecha, fechaStr, slips });
});

// API: candidatos SMM dinámicos según tipo de parte
app.get('/api/smm-candidatos/:tipo', (req, res) => {
    const tipo = decodeURIComponent(req.params.tipo);
    const rows = candidatosSMM(tipo);
    res.json(rows.map(r => ({ id: r.id, nombre: r.nombre, tiempoStr: r.tiempoStr })));
});

// API: historial de un participante para el popup del organigrama
app.get('/api/participante/:id', (req, res) => {
    const p = db.prepare('SELECT * FROM participantes WHERE id = ?').get(req.params.id);
    if (!p) return res.json(null);
    const historial = db.prepare(
        'SELECT asignacion_tipo, fecha FROM historico WHERE participante_id = ? ORDER BY fecha DESC LIMIT 20'
    ).all(req.params.id);
    res.json({ ...p, historial });
});

// ── COPIA DE SEGURIDAD ────────────────────────────────────────────────────────
app.get('/copia-seguridad', (req, res) => {
    const st = fs.statSync(DB_PATH);
    res.render('copia_seguridad', {
        respaldos: listarRespaldos(),
        info: {
            participantes: db.prepare('SELECT COUNT(*) AS c FROM participantes').get().c,
            semanas: db.prepare('SELECT COUNT(*) AS c FROM organigramas').get().c,
            historial: db.prepare('SELECT COUNT(*) AS c FROM historico').get().c,
            tamano: tamanoTexto(st.size),
            modificado: st.mtime.toLocaleString('es-ES', {
                day: '2-digit', month: '2-digit', year: 'numeric',
                hour: '2-digit', minute: '2-digit'
            })
        },
        importado: req.query.importado === '1',
        archivoImportado: req.query.archivo || '',
        respaldoPrevio: req.query.respaldo || '',
        error: req.query.error || ''
    });
});

// Descargar una copia consistente de la base de datos actual.
app.get('/copia-seguridad/descargar', async (req, res) => {
    const temp = path.join(DIR_RESPALDOS, `tmp-descarga-${Date.now()}.db`);
    try {
        await db.backup(temp);
        res.download(temp, `respaldo_organigrama_${fechaHoy()}.db`, () => {
            fs.rm(temp, { force: true }, () => {});
        });
    } catch (e) {
        fs.rm(temp, { force: true }, () => {});
        res.redirect('/copia-seguridad?error=' + encodeURIComponent('No se pudo generar la copia: ' + e.message));
    }
});

// Descargar una copia interna (por ejemplo, la creada antes de importar).
app.get('/copia-seguridad/respaldos/:archivo', (req, res) => {
    const ruta = rutaRespaldoSegura(req.params.archivo);
    if (!ruta) return res.status(404).send('Copia no encontrada.');
    res.download(ruta, path.basename(ruta));
});

// Restaurar una copia subida por el usuario.
app.post('/copia-seguridad/importar', async (req, res) => {
    let temp = null;
    try {
        const nombreOriginal = String(req.body.archivo_nombre || 'respaldo.db');
        let base64 = String(req.body.archivo_base64 || '');

        if (!base64) throw new Error('No se recibió ningún archivo.');
        const coma = base64.indexOf(',');
        if (base64.startsWith('data:') && coma !== -1) base64 = base64.slice(coma + 1);

        const buffer = Buffer.from(base64, 'base64');
        if (!buffer.length) throw new Error('El archivo está vacío o no se pudo leer.');
        if (buffer.length > 20 * 1024 * 1024) throw new Error('El archivo supera el límite de 20 MB.');

        temp = path.join(DIR_RESPALDOS, `tmp-import-${Date.now()}.db`);
        fs.writeFileSync(temp, buffer);
        validarCopiaSQLite(temp);

        // Copia de seguridad interna obligatoria antes de tocar los datos.
        const respaldoPrevio = await crearRespaldoInterno('antes_de_importar');

        restaurando = true;
        try {
            db.close();
            fs.rmSync(DB_PATH + '-wal', { force: true });
            fs.rmSync(DB_PATH + '-shm', { force: true });
            fs.copyFileSync(temp, DB_PATH);
            reabrirBaseDeDatos();
        } catch (e) {
            // Si algo falla al aplicar, se recupera la base anterior.
            try { db.close(); } catch {}
            try {
                fs.rmSync(DB_PATH + '-wal', { force: true });
                fs.rmSync(DB_PATH + '-shm', { force: true });
                fs.copyFileSync(path.join(DIR_RESPALDOS, respaldoPrevio), DB_PATH);
                reabrirBaseDeDatos();
            } catch (e2) {
                console.error('Error al revertir la restauración:', e2);
            }
            throw new Error('No se pudo aplicar la copia; se restauraron los datos anteriores. ' + e.message);
        } finally {
            restaurando = false;
        }

        // Se conserva también una copia del archivo importado, como auditoría.
        const nombreImportado = `importado_${selloHora()}.db`;
        fs.renameSync(temp, path.join(DIR_RESPALDOS, nombreImportado));
        temp = null;

        res.redirect('/copia-seguridad?importado=1'
            + '&archivo=' + encodeURIComponent(path.basename(nombreOriginal))
            + '&respaldo=' + encodeURIComponent(respaldoPrevio));
    } catch (e) {
        if (temp) fs.rm(temp, { force: true }, () => {});
        res.redirect('/copia-seguridad?error=' + encodeURIComponent(e.message));
    }
});

// ── INICIO ────────────────────────────────────────────────────────────────────
const HOST = process.env.ORGANIGRAMA_HOST || '0.0.0.0';
const PORT = Number(process.env.ORGANIGRAMA_PORT || 3000);

// En Windows, si otro proceso ya ocupa el puerto con SO_REUSEADDR, Node puede
// emitir 'listening' y a continuación el error EADDRINUSE. Retrasamos el aviso
// de arranque para no anunciar un servidor que va a cerrarse de inmediato.
let arranqueFallido = false;

const servidor = app.listen(PORT, HOST, () => {
    setTimeout(() => {
        if (!arranqueFallido) console.log(`Servidor listo en http://${HOST}:${PORT}/organigrama`);
    }, 250);
});

servidor.on('error', (error) => {
    arranqueFallido = true;
    if (error.code === 'EADDRINUSE') {
        console.error(`El puerto ${PORT} ya está en uso. ¿Hay otra copia de Organigrama abierta?`);
        process.exit(2);
    }
    console.error(error);
    process.exit(1);
});

// El lanzador de escritorio mantiene abierta la entrada estándar del proceso.
// Si el lanzador se cierra (incluso de forma inesperada), la tubería se cierra
// y apagamos el servidor para no dejar un proceso huérfano ocupando el puerto.
if (process.env.ORGANIGRAMA_EXIT_ON_STDIN_END === '1') {
    process.stdin.resume();
    const apagar = () => {
        console.log('El lanzador se ha cerrado; apagando el servidor.');
        process.exit(0);
    };
    process.stdin.on('end', apagar);
    process.stdin.on('close', apagar);
}
