package com.agroalmacen.agro_almacen_pro

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val updaterChannel = "com.agroalmacen.agro_almacen_pro/updater"
    private val driveSyncChannel = "com.agroalmacen.agro_almacen_pro/drive_sync"

    private val reqCreateDriveDoc = 7101
    private val reqOpenDriveDoc = 7102
    private val reqCreateBinaryDoc = 7103

    private var pendingResult: MethodChannel.Result? = null
    private var pendingWriteContent: String? = null
    private var pendingWriteBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val pkgInfo = packageManager.getPackageInfo(packageName, 0)
                            result.success(pkgInfo.versionName ?: "1.4.0")
                        } catch (e: Exception) {
                            result.success("1.4.0")
                        }
                    }

                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("INVALID_URL", "URL vacía", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // Canal nativo Android Storage Access Framework (SAF) para sincronizar con Google Drive
        // (respaldos JSON y reportes binarios PDF / Excel .xlsx) sin permisos extra.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, driveSyncChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "createAndWriteDocument" -> {
                        if (pendingResult != null) {
                            result.error("BUSY", "Hay otra operación de archivo en curso.", null)
                            return@setMethodCallHandler
                        }
                        val fileName = call.argument<String>("fileName") ?: "AgroAlmacen_Sync.json"
                        val content = call.argument<String>("content") ?: ""
                        pendingResult = result
                        pendingWriteContent = content
                        pendingWriteBytes = null
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/json"
                                putExtra(Intent.EXTRA_TITLE, fileName)
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                                )
                            }
                            startActivityForResult(intent, reqCreateDriveDoc)
                        } catch (e: Exception) {
                            pendingResult = null
                            pendingWriteContent = null
                            result.error("PICKER_ERROR", e.message, null)
                        }
                    }

                    "createAndWriteBinaryDocument" -> {
                        if (pendingResult != null) {
                            result.error("BUSY", "Hay otra operación de archivo en curso.", null)
                            return@setMethodCallHandler
                        }
                        val fileName = call.argument<String>("fileName") ?: "Reporte_AgroAlmacen.pdf"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("INVALID_BYTES", "Contenido binario vacío", null)
                            return@setMethodCallHandler
                        }
                        pendingResult = result
                        pendingWriteContent = null
                        pendingWriteBytes = bytes
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = mimeType
                                putExtra(Intent.EXTRA_TITLE, fileName)
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                                )
                            }
                            startActivityForResult(intent, reqCreateBinaryDoc)
                        } catch (e: Exception) {
                            pendingResult = null
                            pendingWriteBytes = null
                            result.error("PICKER_ERROR", e.message, null)
                        }
                    }

                    "writeToExistingUri" -> {
                        val uriStr = call.argument<String>("uri")
                        val content = call.argument<String>("content") ?: ""
                        if (uriStr.isNullOrBlank()) {
                            result.error("INVALID_URI", "URI vacío", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = Uri.parse(uriStr)
                            writeBytesToUri(uri, content.toByteArray(Charsets.UTF_8))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("WRITE_ERROR", e.message, null)
                        }
                    }

                    "pickAndReadDocument" -> {
                        if (pendingResult != null) {
                            result.error("BUSY", "Hay otra operación de archivo en curso.", null)
                            return@setMethodCallHandler
                        }
                        pendingResult = result
                        pendingWriteContent = null
                        pendingWriteBytes = null
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf(
                                        "application/json",
                                        "text/plain",
                                        "application/octet-stream"
                                    )
                                )
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                                )
                            }
                            startActivityForResult(intent, reqOpenDriveDoc)
                        } catch (e: Exception) {
                            pendingResult = null
                            result.error("PICKER_ERROR", e.message, null)
                        }
                    }

                    "readFromExistingUri" -> {
                        val uriStr = call.argument<String>("uri")
                        if (uriStr.isNullOrBlank()) {
                            result.error("INVALID_URI", "URI vacío", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = Uri.parse(uriStr)
                            val content = readUtf8FromUri(uri)
                            result.success(content)
                        } catch (e: Exception) {
                            result.error("READ_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == reqCreateDriveDoc ||
            requestCode == reqOpenDriveDoc ||
            requestCode == reqCreateBinaryDoc
        ) {
            val callback = pendingResult
            val contentToWrite = pendingWriteContent
            val bytesToWrite = pendingWriteBytes
            pendingResult = null
            pendingWriteContent = null
            pendingWriteBytes = null

            if (callback == null) {
                super.onActivityResult(requestCode, resultCode, data)
                return
            }

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }

            val uri = data.data!!
            var persistable = false
            if (requestCode != reqCreateBinaryDoc) {
                try {
                    val flags = data.flags and (
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                        )
                    if (flags != 0) {
                        contentResolver.takePersistableUriPermission(uri, flags)
                        persistable = true
                    }
                } catch (_: Exception) {
                    persistable = false
                }
            }

            val displayName = resolveDisplayName(uri)

            when (requestCode) {
                reqCreateDriveDoc -> {
                    try {
                        writeBytesToUri(uri, (contentToWrite ?: "").toByteArray(Charsets.UTF_8))
                        callback.success(
                            mapOf(
                                "uri" to uri.toString(),
                                "displayName" to displayName,
                                "persistable" to persistable
                            )
                        )
                    } catch (e: Exception) {
                        callback.error("WRITE_ERROR", e.message, null)
                    }
                }

                reqCreateBinaryDoc -> {
                    try {
                        writeBytesToUri(uri, bytesToWrite ?: ByteArray(0))
                        callback.success(
                            mapOf(
                                "uri" to uri.toString(),
                                "displayName" to displayName
                            )
                        )
                    } catch (e: Exception) {
                        callback.error("WRITE_ERROR", e.message, null)
                    }
                }

                else -> {
                    try {
                        val content = readUtf8FromUri(uri)
                        callback.success(
                            mapOf(
                                "uri" to uri.toString(),
                                "displayName" to displayName,
                                "persistable" to persistable,
                                "content" to content
                            )
                        )
                    } catch (e: Exception) {
                        callback.error("READ_ERROR", e.message, null)
                    }
                }
            }
            return
        }

        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun writeBytesToUri(uri: Uri, bytes: ByteArray) {
        val stream = try {
            contentResolver.openOutputStream(uri, "wt")
        } catch (_: Exception) {
            contentResolver.openOutputStream(uri, "w")
        } ?: throw IllegalStateException("No se pudo abrir el archivo de destino para escritura.")

        stream.use { out ->
            out.write(bytes)
            out.flush()
        }
    }

    private fun readUtf8FromUri(uri: Uri): String {
        val stream = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No se pudo leer el archivo seleccionado.")
        return stream.bufferedReader(Charsets.UTF_8).use { it.readText() }
    }

    private fun resolveDisplayName(uri: Uri): String {
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) {
                            val name = cursor.getString(idx)
                            if (!name.isNullOrBlank()) return name
                        }
                    }
                }
        } catch (_: Exception) {
            // Fallback abajo
        }
        return uri.lastPathSegment ?: "AgroAlmacen_Sync.json"
    }
}
