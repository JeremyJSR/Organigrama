// Lanzador de escritorio de Organigrama.
//
// - Arranca runtime\node.exe oculto con app\app.js y los datos en
//   %APPDATA%\Organigrama (o en ORGANIGRAMA_DATA_DIR si se define).
// - Instancia unica: si ya hay una copia en marcha, solo abre el navegador.
// - Bandeja del sistema con Abrir / carpetas / Salir.
// - Si el lanzador se cierra (incluso de golpe), la entrada estandar del
//   proceso node se cierra y app.js apaga el servidor para no dejar un
//   proceso huerfano ocupando el puerto.
//
// Variables de entorno de prueba (no necesarias para el usuario final):
//   ORGANIGRAMA_DATA_DIR      carpeta de datos alternativa
//   ORGANIGRAMA_PORT          puerto alternativo (por defecto 3000)
//   ORGANIGRAMA_NO_OPEN=1     no abrir el navegador automaticamente
//   ORGANIGRAMA_SILENT_ERRORS=1  no mostrar dialogos de error (solo registro)
//   ORGANIGRAMA_AUTOEXIT_MS   cerrar solo tras N milisegundos
//   ORGANIGRAMA_MUTEX         nombre del mutex (para pruebas aisladas)

using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("Organigrama")]
[assembly: System.Reflection.AssemblyProduct("Organigrama")]
[assembly: System.Reflection.AssemblyDescription("Lanzador de Organigrama para Windows")]
[assembly: System.Reflection.AssemblyCompany("Organigrama")]
[assembly: System.Reflection.AssemblyVersion("1.0.0.0")]
[assembly: System.Reflection.AssemblyFileVersion("1.0.0.0")]

namespace Organigrama
{
    internal static class Programa
    {
        // ORGANIGRAMA_MUTEX permite aislar las pruebas del build de una copia
        // real que el usuario tenga abierta en ese momento.
        private static readonly string NombreMutex =
            Environment.GetEnvironmentVariable("ORGANIGRAMA_MUTEX") ?? "Local\\OrganigramaLanzador_v1";

        [STAThread]
        private static int Main(string[] args)
        {
            Application.EnableVisualStyles();

            bool creado;
            using (Mutex mutex = new Mutex(true, NombreMutex, out creado))
            {
                if (!creado)
                {
                    // Otra instancia tiene el control: abrimos la pestana y salimos.
                    int pid;
                    if (EsperarServidor(Configuracion.Puerto, 15000, out pid))
                    {
                        AbrirNavegador(Configuracion.Url(Configuracion.Puerto));
                    }
                    else if (!Configuracion.Silencioso)
                    {
                        MessageBox.Show(
                            "Organigrama ya se esta iniciando en otra ventana.\n\n" +
                            "Espera unos segundos y vuelve a abrir Organigrama.exe.",
                            "Organigrama", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    }
                    return 0;
                }

                try
                {
                    using (ContextoBandeja contexto = new ContextoBandeja())
                    {
                        Application.Run(contexto);
                    }
                    return 0;
                }
                catch (ErrorAmigable error)
                {
                    Registro.Escribir("ERROR: " + error.Message);
                    if (!Configuracion.Silencioso) MostrarError(error.Message);
                    return 1;
                }
                catch (Exception error)
                {
                    Registro.Escribir("ERROR inesperado: " + error);
                    if (!Configuracion.Silencioso) MostrarError("Error inesperado:\n\n" + error.Message);
                    return 1;
                }
            }
        }

        internal static void MostrarError(string mensaje)
        {
            MessageBox.Show(
                mensaje + "\n\nRegistro: " + Registro.RutaArchivo,
                "Organigrama", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }

        internal static bool ConsultarSalud(int puerto, int timeoutMs, out string cuerpo, out int pid)
        {
            cuerpo = null;
            pid = 0;

            HttpWebRequest peticion = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + puerto + "/health");
            peticion.Proxy = null;
            peticion.Timeout = timeoutMs;
            peticion.ReadWriteTimeout = timeoutMs;
            peticion.KeepAlive = false;

            using (WebResponse respuesta = peticion.GetResponse())
            {
                if (((HttpWebResponse)respuesta).StatusCode != HttpStatusCode.OK) return false;
                using (Stream flujo = respuesta.GetResponseStream())
                using (StreamReader lector = new StreamReader(flujo, Encoding.UTF8))
                {
                    cuerpo = lector.ReadToEnd();
                }
            }

            // Solo damos por buena una instancia que sea realmente Organigrama.
            if (cuerpo.IndexOf("\"app\":\"organigrama\"", StringComparison.OrdinalIgnoreCase) < 0) return false;

            int indice = cuerpo.IndexOf("\"pid\":", StringComparison.Ordinal);
            if (indice >= 0)
            {
                int inicio = indice + 6;
                int fin = inicio;
                while (fin < cuerpo.Length && cuerpo[fin] >= '0' && cuerpo[fin] <= '9') fin++;
                int.TryParse(cuerpo.Substring(inicio, fin - inicio), out pid);
            }
            return true;
        }

        internal static bool EsperarServidor(int puerto, int timeoutMs, out int pid)
        {
            pid = 0;
            Stopwatch reloj = Stopwatch.StartNew();
            while (reloj.ElapsedMilliseconds < timeoutMs)
            {
                string cuerpo;
                int encontrado;
                try
                {
                    if (ConsultarSalud(puerto, 1000, out cuerpo, out encontrado))
                    {
                        pid = encontrado;
                        return true;
                    }
                }
                catch
                {
                    // Aun no escucha: seguimos esperando.
                }
                Thread.Sleep(300);
            }
            return false;
        }

        internal static void AbrirNavegador(string url)
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(url);
                psi.UseShellExecute = true;
                Process.Start(psi);
            }
            catch (Exception error)
            {
                try
                {
                    Process.Start("cmd.exe", "/c start \"\" \"" + url + "\"");
                }
                catch
                {
                    Registro.Escribir("No se pudo abrir el navegador (" + url + "): " + error.Message);
                }
            }
        }

        internal static void AbrirCarpeta(string ruta)
        {
            try
            {
                if (!Directory.Exists(ruta)) Directory.CreateDirectory(ruta);
                ProcessStartInfo psi = new ProcessStartInfo("explorer.exe", "\"" + ruta + "\"");
                psi.UseShellExecute = true;
                Process.Start(psi);
            }
            catch (Exception error)
            {
                Registro.Escribir("No se pudo abrir la carpeta " + ruta + ": " + error.Message);
            }
        }
    }

    internal sealed class ContextoBandeja : ApplicationContext
    {
        private readonly int puerto;
        private readonly string url;
        private Process nodo;
        private NotifyIcon bandeja;
        private System.Windows.Forms.Timer temporizador;
        private volatile bool cerrando;
        private int pidExistente;

        internal ContextoBandeja()
        {
            Directory.CreateDirectory(Configuracion.DataDir);
            Directory.CreateDirectory(Configuracion.LogsDir);
            Directory.CreateDirectory(Path.Combine(Configuracion.DataDir, "respaldos"));

            Registro.Escribir("=== Inicio del lanzador ===");
            Registro.Escribir("Programa: " + Configuracion.BaseDir);
            Registro.Escribir("Datos:    " + Configuracion.DataDir);
            Registro.Escribir("Puerto:   " + Configuracion.Puerto);

            ImportarDatosIniciales();

            puerto = Configuracion.Puerto;
            url = Configuracion.Url(puerto);

            int pid;
            if (Programa.EsperarServidor(puerto, 1500, out pid))
            {
                pidExistente = pid;
                Registro.Escribir("Ya habia un servidor de Organigrama en marcha (PID " + pid + ").");
            }
            else
            {
                IniciarServidor();
            }

            CrearBandeja();
            Registro.Escribir("Listo: " + url);

            if (Configuracion.AbrirNavegadorAuto) Programa.AbrirNavegador(url);

            if (Configuracion.AutoSalirMs > 0)
            {
                temporizador = new System.Windows.Forms.Timer();
                temporizador.Interval = Configuracion.AutoSalirMs;
                temporizador.Tick += delegate { Salir(); };
                temporizador.Start();
            }
        }

        private void IniciarServidor()
        {
            string nodePath = Path.Combine(Configuracion.BaseDir, "runtime", "node.exe");
            if (!File.Exists(nodePath)) nodePath = Path.Combine(Configuracion.BaseDir, "node.exe");
            if (!File.Exists(nodePath))
            {
                throw new ErrorAmigable(
                    "No se encuentra el motor de la aplicacion:\n\n" + nodePath + "\n\n" +
                    "Descomprime el ZIP completo en una carpeta tuya (Escritorio, Documentos o un USB) " +
                    "y vuelve a intentarlo.");
            }

            string appPath = Path.Combine(Configuracion.BaseDir, "app", "app.js");
            if (!File.Exists(appPath))
            {
                throw new ErrorAmigable(
                    "No se encuentra la aplicacion:\n\n" + appPath + "\n\n" +
                    "Descomprime de nuevo el ZIP completo sobre la carpeta actual.");
            }

            ProcessStartInfo psi = new ProcessStartInfo(nodePath, "\"" + appPath + "\"");
            psi.WorkingDirectory = Path.GetDirectoryName(appPath);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardInput = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = new UTF8Encoding(false);
            psi.StandardErrorEncoding = new UTF8Encoding(false);
            psi.EnvironmentVariables["ORGANIGRAMA_DATA_DIR"] = Configuracion.DataDir;
            psi.EnvironmentVariables["ORGANIGRAMA_DB"] = "node";
            psi.EnvironmentVariables["ORGANIGRAMA_HOST"] = "127.0.0.1";
            psi.EnvironmentVariables["ORGANIGRAMA_PORT"] = puerto.ToString();
            psi.EnvironmentVariables["ORGANIGRAMA_EXIT_ON_STDIN_END"] = "1";

            nodo = new Process();
            nodo.StartInfo = psi;
            nodo.OutputDataReceived += SalidaNodo;
            nodo.ErrorDataReceived += SalidaNodo;
            nodo.EnableRaisingEvents = true;
            nodo.Exited += NodoSalio;
            nodo.Start();
            nodo.BeginOutputReadLine();
            nodo.BeginErrorReadLine();
            Registro.Escribir("node.exe iniciado (PID " + nodo.Id + ").");

            bool listo = false;
            int pidNuevo = 0;
            Stopwatch reloj = Stopwatch.StartNew();
            while (reloj.ElapsedMilliseconds < 45000)
            {
                if (Programa.EsperarServidor(puerto, 1200, out pidNuevo))
                {
                    listo = true;
                    break;
                }
                if (nodo.HasExited) break;
            }

            if (listo)
            {
                Registro.Escribir("Servidor listo en " + url + " (PID " + pidNuevo + ").");
                return;
            }

            Thread.Sleep(500); // deja que lleguen las ultimas lineas de node
            if (nodo.HasExited)
            {
                throw new ErrorAmigable(
                    "El servidor no pudo arrancar (codigo de salida " + nodo.ExitCode + ").\n\n" +
                    "Puede que el puerto " + puerto + " este ocupado por otro programa, " +
                    "o que falten archivos en la carpeta.\n\n" +
                    "Ultimas lineas del registro:\n" + Registro.LeerCola(12));
            }

            throw new ErrorAmigable(
                "El servidor no responde en http://127.0.0.1:" + puerto + "/organigrama " +
                "despues de 45 segundos.\n\nRevisa el registro para mas detalles.");
        }

        private void SalidaNodo(object remitente, DataReceivedEventArgs evento)
        {
            if (evento.Data == null) return;
            Registro.Escribir("node> " + evento.Data);
        }

        private void NodoSalio(object remitente, EventArgs evento)
        {
            try
            {
                if (cerrando) return;
                int codigo = -1;
                try { if (nodo != null) codigo = nodo.ExitCode; }
                catch { }
                Registro.Escribir("El servidor se ha detenido (codigo " + codigo + ").");
                if (bandeja != null)
                {
                    bandeja.ShowBalloonTip(6000, "Organigrama",
                        "El servidor se ha detenido. Cierra desde la bandeja y vuelve a abrir Organigrama.exe.",
                        ToolTipIcon.Warning);
                }
            }
            catch
            {
                // Nunca dejamos que un fallo al avisar tumbe el lanzador.
            }
        }

        private void CrearBandeja()
        {
            bandeja = new NotifyIcon();
            bandeja.Icon = CargarIcono();
            bandeja.Text = "Organigrama (127.0.0.1:" + puerto + ")";

            ContextMenuStrip menu = new ContextMenuStrip();
            ToolStripMenuItem abrir = new ToolStripMenuItem("Abrir Organigrama");
            abrir.Font = new Font(abrir.Font, FontStyle.Bold);
            abrir.Click += delegate { Programa.AbrirNavegador(url); };
            menu.Items.Add(abrir);
            menu.Items.Add(new ToolStripMenuItem("Abrir carpeta de datos", null,
                delegate { Programa.AbrirCarpeta(Configuracion.DataDir); }));
            menu.Items.Add(new ToolStripMenuItem("Abrir carpeta de registros", null,
                delegate { Programa.AbrirCarpeta(Configuracion.LogsDir); }));
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(new ToolStripMenuItem("Salir", null, delegate { Salir(); }));

            bandeja.ContextMenuStrip = menu;
            bandeja.DoubleClick += delegate { Programa.AbrirNavegador(url); };
            bandeja.Visible = true;
        }

        private static Icon CargarIcono()
        {
            try
            {
                Icon icono = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                if (icono != null) return icono;
            }
            catch
            {
                // Sin icono propio usamos el generico de Windows.
            }
            return SystemIcons.Application;
        }

        private void ImportarDatosIniciales()
        {
            string marca = Path.Combine(Configuracion.DataDir, ".importacion-inicial");
            if (File.Exists(marca))
            {
                Registro.Escribir("La importacion inicial ya se hizo anteriormente.");
                return;
            }

            string origen = Path.Combine(Configuracion.BaseDir, "organigrama.db");
            if (!File.Exists(origen))
            {
                Registro.Escribir("No hay organigrama.db junto al ejecutable; se empieza de cero.");
                return;
            }

            string destino = Path.Combine(Configuracion.DataDir, "organigrama.db");
            if (File.Exists(destino))
            {
                Registro.Escribir("Ya existen datos en " + destino + "; no se importa el archivo junto al ejecutable.");
                return;
            }

            try
            {
                foreach (string sufijo in new string[] { "", "-wal", "-shm" })
                {
                    string archivoOrigen = origen + sufijo;
                    if (!File.Exists(archivoOrigen)) continue;
                    File.Copy(archivoOrigen, destino + sufijo, false);
                }
                Registro.Escribir("Importada la base de datos inicial: " + origen + " -> " + destino);

                string respaldosOrigen = Path.Combine(Configuracion.BaseDir, "respaldos");
                string respaldosDestino = Path.Combine(Configuracion.DataDir, "respaldos");
                if (Directory.Exists(respaldosOrigen))
                {
                    Directory.CreateDirectory(respaldosDestino);
                    int copiados = 0;
                    foreach (string archivo in Directory.GetFiles(respaldosOrigen, "*.db"))
                    {
                        string objetivo = Path.Combine(respaldosDestino, Path.GetFileName(archivo));
                        if (File.Exists(objetivo)) continue;
                        File.Copy(archivo, objetivo, false);
                        copiados++;
                    }
                    if (copiados > 0) Registro.Escribir("Copiados " + copiados + " respaldos iniciales.");
                }

                File.WriteAllText(marca,
                    "Datos importados desde: " + origen + Environment.NewLine +
                    "Fecha: " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + Environment.NewLine,
                    new UTF8Encoding(false));
                Registro.Escribir("Importacion inicial completada.");
            }
            catch (Exception error)
            {
                Registro.Escribir("ERROR al importar datos iniciales: " + error.Message);
                throw new ErrorAmigable(
                    "No se pudieron importar los datos que estan junto a Organigrama.exe.\n\n" +
                    "El archivo original NO se ha borrado.\n\n" +
                    "Detalle: " + error.Message);
            }
        }

        private void Salir()
        {
            if (cerrando) return;
            cerrando = true;
            Registro.Escribir("Cerrando el lanzador...");
            if (temporizador != null)
            {
                temporizador.Stop();
                temporizador.Dispose();
                temporizador = null;
            }
            DetenerServidor();
            if (bandeja != null)
            {
                bandeja.Visible = false;
                bandeja.Dispose();
                bandeja = null;
            }
            Registro.Escribir("Lanzador cerrado.");
            ExitThread();
        }

        private void DetenerServidor()
        {
            Process proceso = nodo;
            nodo = null;
            if (proceso != null)
            {
                try
                {
                    if (!proceso.HasExited)
                    {
                        try { proceso.StandardInput.Close(); }
                        catch { }
                        if (!proceso.WaitForExit(5000))
                        {
                            Registro.Escribir("node.exe no se cerro a tiempo; se fuerza su finalizacion.");
                            proceso.Kill();
                            proceso.WaitForExit(3000);
                        }
                    }
                }
                catch (Exception error)
                {
                    Registro.Escribir("Aviso al detener el servidor: " + error.Message);
                }
                finally
                {
                    try { proceso.Dispose(); }
                    catch { }
                }
                return;
            }

            if (pidExistente > 0)
            {
                try
                {
                    Process ajeno = Process.GetProcessById(pidExistente);
                    ajeno.Kill();
                    Registro.Escribir("Detenido el servidor previo (PID " + pidExistente + ").");
                }
                catch (Exception error)
                {
                    Registro.Escribir("No se pudo detener el servidor previo (PID " + pidExistente + "): " + error.Message);
                }
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                cerrando = true;
                DetenerServidor();
                if (temporizador != null)
                {
                    temporizador.Dispose();
                    temporizador = null;
                }
                if (bandeja != null)
                {
                    bandeja.Visible = false;
                    bandeja.Dispose();
                    bandeja = null;
                }
            }
            base.Dispose(disposing);
        }
    }

    internal sealed class ErrorAmigable : Exception
    {
        internal ErrorAmigable(string mensaje) : base(mensaje) { }
    }

    internal static class Configuracion
    {
        internal static readonly string BaseDir;
        internal static readonly string DataDir;
        internal static readonly string LogsDir;
        internal static readonly int Puerto;
        internal static readonly bool Silencioso;
        internal static readonly bool AbrirNavegadorAuto;
        internal static readonly int AutoSalirMs;

        static Configuracion()
        {
            BaseDir = Path.GetDirectoryName(Application.ExecutablePath);

            string datos = Environment.GetEnvironmentVariable("ORGANIGRAMA_DATA_DIR");
            if (string.IsNullOrEmpty(datos))
            {
                datos = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                    "Organigrama");
            }
            try { DataDir = Path.GetFullPath(datos); }
            catch { DataDir = datos; }

            LogsDir = Path.Combine(DataDir, "logs");

            int puerto;
            string textoPuerto = Environment.GetEnvironmentVariable("ORGANIGRAMA_PORT");
            if (!string.IsNullOrEmpty(textoPuerto) && int.TryParse(textoPuerto, out puerto) && puerto > 0 && puerto < 65536)
            {
                Puerto = puerto;
            }
            else
            {
                Puerto = 3000;
            }

            Silencioso = Environment.GetEnvironmentVariable("ORGANIGRAMA_SILENT_ERRORS") == "1";
            AbrirNavegadorAuto = Environment.GetEnvironmentVariable("ORGANIGRAMA_NO_OPEN") != "1";

            int auto;
            string textoAuto = Environment.GetEnvironmentVariable("ORGANIGRAMA_AUTOEXIT_MS");
            if (!string.IsNullOrEmpty(textoAuto) && int.TryParse(textoAuto, out auto) && auto > 0)
            {
                AutoSalirMs = auto;
            }
            else
            {
                AutoSalirMs = 0;
            }
        }

        internal static string Url(int puerto)
        {
            return "http://127.0.0.1:" + puerto + "/organigrama";
        }
    }

    internal static class Registro
    {
        private static readonly object Candado = new object();
        private static readonly Encoding Utf8 = new UTF8Encoding(false);

        internal static string RutaArchivo
        {
            get { return Path.Combine(Configuracion.LogsDir, "lanzador.log"); }
        }

        internal static void Escribir(string mensaje)
        {
            try
            {
                lock (Candado)
                {
                    Directory.CreateDirectory(Configuracion.LogsDir);
                    string ruta = RutaArchivo;
                    try
                    {
                        FileInfo info = new FileInfo(ruta);
                        if (info.Exists && info.Length > 1024 * 1024)
                        {
                            string anterior = Path.Combine(Configuracion.LogsDir, "lanzador.1.log");
                            if (File.Exists(anterior)) File.Delete(anterior);
                            File.Move(ruta, anterior);
                        }
                    }
                    catch
                    {
                        // Si no se puede rotar, seguimos escribiendo en el mismo archivo.
                    }
                    File.AppendAllText(ruta,
                        DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + mensaje + Environment.NewLine,
                        Utf8);
                }
            }
            catch
            {
                // El registro nunca debe impedir que arranque la aplicacion.
            }
        }

        internal static string LeerCola(int lineas)
        {
            try
            {
                string ruta = RutaArchivo;
                if (!File.Exists(ruta)) return "(sin registro)";
                string[] todas = File.ReadAllLines(ruta, Utf8);
                int desde = Math.Max(0, todas.Length - lineas);
                StringBuilder texto = new StringBuilder();
                for (int i = desde; i < todas.Length; i++) texto.AppendLine(todas[i]);
                return texto.ToString().TrimEnd();
            }
            catch (Exception error)
            {
                return "(no se pudo leer el registro: " + error.Message + ")";
            }
        }
    }
}
