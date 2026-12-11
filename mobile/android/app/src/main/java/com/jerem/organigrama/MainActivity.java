package com.jerem.organigrama;

import android.Manifest;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.system.Os;
import android.util.Base64;
import android.webkit.DownloadListener;
import android.webkit.JavascriptInterface;
import android.webkit.URLUtil;
import android.webkit.WebView;
import android.widget.Toast;

import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;

import com.getcapacitor.BridgeActivity;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

/**
 * Guarda en la carpeta Descargas del teléfono los archivos que genera la app.
 *
 * El WebView no descarga por sí solo las respuestas con Content-Disposition.
 * Por eso:
 *  - DownloadListener atiende los enlaces .db del servidor local.
 *  - AndroidOrganigrama.guardarImagen() recibe los PNG generados por html2canvas.
 */
public class MainActivity extends BridgeActivity {

    private static final int PERMISO_ALMACENAMIENTO = 1001;

    @Override
    public void onCreate(Bundle savedInstanceState) {
        // Node debe usar la zona horaria del teléfono; si no, fechas y
        // nombres de respaldos pueden calcularse en UTC.
        try {
            Os.setenv("TZ", TimeZone.getDefault().getID(), true);
        } catch (Exception ignored) {
        }

        super.onCreate(savedInstanceState);

        WebView webView = getBridge().getWebView();
        webView.addJavascriptInterface(new InterfazWeb(), "AndroidOrganigrama");
        webView.setDownloadListener(new DownloadListener() {
            @Override
            public void onDownloadStart(String url, String userAgent, String contentDisposition,
                                        String mimeType, long contentLength) {
                descargar(url, contentDisposition, mimeType);
            }
        });
    }

    private void descargar(String url, String contentDisposition, String mimeType) {
        aviso("Descargando…");
        new Thread(() -> {
            try {
                if (url.startsWith("data:")) {
                    guardarDataUrl("descarga_" + marcaTiempo(), url);
                    return;
                }
                if (url.startsWith("blob:")) {
                    throw new Exception("El formato de descarga no es compatible.");
                }

                HttpURLConnection conexion = (HttpURLConnection) new URL(url).openConnection();
                conexion.setConnectTimeout(15000);
                conexion.setReadTimeout(60000);
                conexion.setRequestMethod("GET");
                conexion.connect();

                int codigo = conexion.getResponseCode();
                if (codigo < 200 || codigo >= 300) {
                    throw new Exception("El servidor respondió " + codigo);
                }

                String cabecera = conexion.getHeaderField("Content-Disposition");
                if (cabecera == null) cabecera = contentDisposition;

                String tipo = conexion.getContentType();
                if (tipo == null || tipo.trim().isEmpty()) tipo = mimeType;

                String nombre = URLUtil.guessFileName(url, cabecera, tipo);
                if (nombre == null || nombre.trim().isEmpty()) {
                    nombre = "descarga_" + marcaTiempo();
                }

                try (InputStream entrada = conexion.getInputStream()) {
                    guardarArchivo(nombre, tipo, entrada);
                } finally {
                    conexion.disconnect();
                }
                aviso("Guardado en Descargas: " + nombre);
            } catch (Exception e) {
                aviso("No se pudo descargar: " + mensaje(e));
            }
        }).start();
    }

    private void guardarDataUrl(String nombre, String dataUrl) throws Exception {
        int coma = dataUrl.indexOf(',');
        if (coma < 0) throw new Exception("Datos de imagen no válidos.");

        String cabecera = dataUrl.substring(5, coma);
        String tipo = cabecera.split(";")[0];
        if (tipo.trim().isEmpty()) tipo = "application/octet-stream";

        byte[] bytes = Base64.decode(dataUrl.substring(coma + 1), Base64.DEFAULT);
        try (InputStream entrada = new ByteArrayInputStream(bytes)) {
            guardarArchivo(nombre, tipo, entrada);
        }
        aviso("Guardado en Descargas: " + limpiarNombre(nombre));
    }

    private void guardarArchivo(String nombre, String mimeType, InputStream entrada) throws Exception {
        String nombreSeguro = limpiarNombre(nombre);
        String tipo = (mimeType == null || mimeType.trim().isEmpty())
            ? "application/octet-stream"
            : mimeType;

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            guardarConMediaStore(nombreSeguro, tipo, entrada);
        } else {
            guardarLegacy(nombreSeguro, entrada);
        }
    }

    private void guardarConMediaStore(String nombre, String tipo, InputStream entrada) throws Exception {
        ContentResolver resolver = getContentResolver();
        ContentValues valores = new ContentValues();
        valores.put(MediaStore.MediaColumns.DISPLAY_NAME, nombre);
        valores.put(MediaStore.MediaColumns.MIME_TYPE, tipo);
        valores.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
        valores.put(MediaStore.MediaColumns.IS_PENDING, 1);

        Uri uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, valores);
        if (uri == null) throw new Exception("No se pudo crear el archivo en Descargas.");

        try (OutputStream salida = resolver.openOutputStream(uri)) {
            if (salida == null) throw new Exception("No se pudo abrir el archivo de destino.");
            copiar(entrada, salida);
        } catch (Exception e) {
            resolver.delete(uri, null, null);
            throw e;
        }

        valores.clear();
        valores.put(MediaStore.MediaColumns.IS_PENDING, 0);
        resolver.update(uri, valores, null, null);
    }

    private void guardarLegacy(String nombre, InputStream entrada) throws Exception {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_EXTERNAL_STORAGE)
            != PackageManager.PERMISSION_GRANTED) {
            runOnUiThread(() -> ActivityCompat.requestPermissions(
                MainActivity.this,
                new String[] { Manifest.permission.WRITE_EXTERNAL_STORAGE },
                PERMISO_ALMACENAMIENTO
            ));
            throw new Exception("Permiso de almacenamiento solicitado; vuelve a intentar la descarga.");
        }

        File carpeta = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS);
        if (!carpeta.exists() && !carpeta.mkdirs()) {
            throw new Exception("No se pudo crear la carpeta Descargas.");
        }

        String base = nombre;
        String extension = "";
        int punto = nombre.lastIndexOf('.');
        if (punto > 0) {
            base = nombre.substring(0, punto);
            extension = nombre.substring(punto);
        }

        File destino = new File(carpeta, nombre);
        int contador = 1;
        while (destino.exists()) {
            destino = new File(carpeta, base + " (" + contador++ + ")" + extension);
        }

        try (OutputStream salida = new FileOutputStream(destino)) {
            copiar(entrada, salida);
        }
    }

    private static void copiar(InputStream entrada, OutputStream salida) throws Exception {
        byte[] buffer = new byte[8192];
        int leidos;
        while ((leidos = entrada.read(buffer)) != -1) {
            salida.write(buffer, 0, leidos);
        }
        salida.flush();
    }

    private static String limpiarNombre(String nombre) {
        String limpio = nombre == null ? "" : nombre.replaceAll("[\\\\/:*?\"<>|]", "_").trim();
        if (limpio.isEmpty()) limpio = "descarga_" + marcaTiempo();
        return limpio;
    }

    private static String marcaTiempo() {
        return new SimpleDateFormat("yyyy-MM-dd_HH-mm-ss", Locale.US).format(new Date());
    }

    private static String mensaje(Exception e) {
        String texto = e.getMessage();
        return (texto == null || texto.trim().isEmpty()) ? e.getClass().getSimpleName() : texto;
    }

    private void aviso(String texto) {
        runOnUiThread(() -> Toast.makeText(MainActivity.this, texto, Toast.LENGTH_LONG).show());
    }

    private class InterfazWeb {

        @JavascriptInterface
        public void guardarImagen(String nombre, String dataUrl) {
            try {
                if (dataUrl == null || !dataUrl.startsWith("data:image/")) {
                    throw new Exception("La imagen no tiene un formato válido.");
                }
                guardarDataUrl(nombre, dataUrl);
            } catch (Exception e) {
                aviso("No se pudo guardar la imagen: " + mensaje(e));
            }
        }
    }
}
