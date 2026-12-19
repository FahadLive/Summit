package `in`.drapelive.summit

import android.content.ContentUris
import android.content.ContentValues
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

/**
 * Stores automatic JSON backups in the public Documents/Summit/Backups folder
 * using MediaStore on Android 10+. These files are visible to the user, are
 * not deleted when the app is uninstalled, and need no storage permission.
 * Older Android versions use the app's external files folder instead.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "summit/backup"
    private val folderPath = Environment.DIRECTORY_DOCUMENTS + "/Summit/Backups"

    private val usesMediaStore: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "write" -> {
                            val name = call.argument<String>("name")
                            val contents = call.argument<String>("contents")
                            if (name == null || contents == null) {
                                result.error("BAD_ARGS", "name and contents are required", null)
                            } else {
                                writeBackup(name, contents)
                                result.success(null)
                            }
                        }
                        "read" -> {
                            val name = call.argument<String>("name")
                            if (name == null) {
                                result.error("BAD_ARGS", "name is required", null)
                            } else {
                                result.success(readBackup(name))
                            }
                        }
                        "list" -> result.success(listBackups())
                        "delete" -> {
                            val name = call.argument<String>("name")
                            if (name == null) {
                                result.error("BAD_ARGS", "name is required", null)
                            } else {
                                deleteBackup(name)
                                result.success(null)
                            }
                        }
                        "location" -> result.success(locationLabel())
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("BACKUP_ERROR", error.message ?: "Backup failed", null)
                }
            }
    }

    private fun validateName(name: String) {
        if (
            name.isEmpty() ||
            name.contains('/') ||
            name.contains('\\') ||
            name.contains("..")
        ) {
            throw IOException("Invalid backup file name")
        }
    }

    private fun collection(): Uri =
        MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)

    private fun findUri(name: String): Uri? {
        val projection = arrayOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.RELATIVE_PATH,
        )
        val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} = ?"
        contentResolver.query(collection(), projection, selection, arrayOf(name), null)
            ?.use { cursor ->
                while (cursor.moveToNext()) {
                    val path = cursor.getString(1) ?: continue
                    if (path.trimEnd('/') == folderPath) {
                        return ContentUris.withAppendedId(collection(), cursor.getLong(0))
                    }
                }
            }
        return null
    }

    private fun writeBackup(name: String, contents: String) {
        validateName(name)
        if (!usesMediaStore) {
            val file = legacyFile(name)
            file.parentFile?.mkdirs()
            file.writeText(contents, Charsets.UTF_8)
            return
        }
        val bytes = contents.toByteArray(Charsets.UTF_8)
        val existing = findUri(name)
        if (existing != null) {
            contentResolver.openOutputStream(existing, "wt")?.use { it.write(bytes) }
                ?: throw IOException("Could not open backup file for writing")
            return
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
            put(MediaStore.MediaColumns.RELATIVE_PATH, folderPath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(collection(), values)
            ?: throw IOException("Could not create backup file")
        try {
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IOException("Could not open new backup file for writing")
            val complete = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            contentResolver.update(uri, complete, null, null)
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }

    private fun readBackup(name: String): String? {
        validateName(name)
        if (!usesMediaStore) {
            val file = legacyFile(name)
            return if (file.exists()) file.readText(Charsets.UTF_8) else null
        }
        val uri = findUri(name) ?: return null
        return contentResolver.openInputStream(uri)
            ?.bufferedReader(Charsets.UTF_8)
            ?.use { it.readText() }
    }

    private fun listBackups(): List<String> {
        if (!usesMediaStore) {
            return legacyDir()
                .listFiles { file ->
                    file.isFile &&
                        file.name.startsWith("summit-") &&
                        file.name.endsWith(".json")
                }
                ?.map { it.name }
                ?: emptyList()
        }
        val names = mutableListOf<String>()
        val projection = arrayOf(
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.RELATIVE_PATH,
        )
        val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?"
        contentResolver.query(
            collection(),
            projection,
            selection,
            arrayOf("summit-%"),
            null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val displayName = cursor.getString(0) ?: continue
                val path = cursor.getString(1) ?: continue
                if (path.trimEnd('/') != folderPath) continue
                if (displayName.startsWith("summit-") && displayName.endsWith(".json")) {
                    names.add(displayName)
                }
            }
        }
        return names
    }

    private fun deleteBackup(name: String) {
        validateName(name)
        if (!usesMediaStore) {
            val file = legacyFile(name)
            if (file.exists()) file.delete()
            return
        }
        val uri = findUri(name) ?: return
        contentResolver.delete(uri, null, null)
    }

    private fun locationLabel(): String =
        if (usesMediaStore) folderPath else legacyDir().path

    private fun legacyDir(): File {
        val base = getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS) ?: filesDir
        return File(base, "Summit/Backups")
    }

    private fun legacyFile(name: String): File = File(legacyDir(), name)
}
