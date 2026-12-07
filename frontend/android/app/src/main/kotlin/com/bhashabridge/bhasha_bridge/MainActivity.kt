package com.bhashabridge.bhasha_bridge

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentProviderOperation
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import android.provider.OpenableColumns
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.bhashabridge.bhasha_bridge/device_contacts"
    private val shareChannelName = "com.bhashabridge.bhasha_bridge/share"
    private val documentChannelName = "com.bhashabridge.bhasha_bridge/documents"
    private val pickDocumentRequestCode = 4102
    private val maxDocumentBytes = 10 * 1024 * 1024
    private var pendingDocumentResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "updateOrCreateContact") {
                    val oldName = call.argument<String>("oldName") ?: ""
                    val oldPhone = call.argument<String>("oldPhone") ?: ""
                    val newName = call.argument<String>("newName") ?: ""
                    val newPhone = call.argument<String>("newPhone") ?: ""
                    try {
                        val status = updateOrCreatePhoneContact(
                            oldName = oldName,
                            oldPhone = oldPhone,
                            newName = newName,
                            newPhone = newPhone,
                        )
                        result.success(status)
                    } catch (e: Exception) {
                        result.error("CONTACTS_SYNC_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "shareImage") {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val title = call.argument<String>("title") ?: "Share photo"
                    val text = call.argument<String>("text") ?: ""
                    try {
                        val file = File(filePath)
                        if (!file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(
                            this,
                            "${packageName}.fileprovider",
                            file,
                        )
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "image/*"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            if (text.isNotEmpty()) {
                                putExtra(Intent.EXTRA_TEXT, text)
                            }
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooser = Intent.createChooser(shareIntent, title)
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, documentChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickDocument" -> {
                        pendingDocumentResult?.success(null)
                        pendingDocumentResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, pickDocumentRequestCode)
                        } catch (e: Exception) {
                            pendingDocumentResult = null
                            result.error("PICK_DOCUMENT_FAILED", e.message, null)
                        }
                    }

                    "openDocument" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        val mimeType = call.argument<String>("mimeType") ?: ""
                        val title = call.argument<String>("title") ?: "Open document"
                        try {
                            val file = File(filePath)
                            if (!file.exists()) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${packageName}.fileprovider",
                                file,
                            )
                            val resolvedMime = mimeType.trim().ifEmpty { "*/*" }
                            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, resolvedMime)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            try {
                                startActivity(Intent.createChooser(viewIntent, title))
                            } catch (_: ActivityNotFoundException) {
                                val fallbackShare = Intent(Intent.ACTION_SEND).apply {
                                    type = resolvedMime
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(Intent.createChooser(fallbackShare, title))
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_DOCUMENT_FAILED", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickDocumentRequestCode) {
            return
        }
        val callback = pendingDocumentResult ?: return
        pendingDocumentResult = null
        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            callback.success(null)
            return
        }

        Thread {
            try {
                var fileName = ""
                var reportedSize = -1L
                contentResolver.query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (nameIdx >= 0) {
                            fileName = cursor.getString(nameIdx) ?: ""
                        }
                        val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                            reportedSize = cursor.getLong(sizeIdx)
                        }
                    }
                }
                if (fileName.isBlank()) {
                    fileName = uri.lastPathSegment?.substringAfterLast('/') ?: "document"
                }
                if (reportedSize > maxDocumentBytes) {
                    runOnUiThread {
                        callback.success(
                            mapOf(
                                "tooLarge" to true,
                                "fileName" to fileName,
                            ),
                        )
                    }
                    return@Thread
                }

                val mimeType = contentResolver.getType(uri) ?: ""
                val buffer = ByteArrayOutputStream()
                val chunk = ByteArray(16 * 1024)
                var totalRead = 0
                var tooLarge = false
                contentResolver.openInputStream(uri)?.use { input ->
                    while (true) {
                        val read = input.read(chunk)
                        if (read == -1) break
                        totalRead += read
                        if (totalRead > maxDocumentBytes) {
                            tooLarge = true
                            break
                        }
                        buffer.write(chunk, 0, read)
                    }
                } ?: run {
                    runOnUiThread { callback.success(null) }
                    return@Thread
                }

                if (tooLarge) {
                    runOnUiThread {
                        callback.success(
                            mapOf(
                                "tooLarge" to true,
                                "fileName" to fileName,
                            ),
                        )
                    }
                    return@Thread
                }

                val bytes = buffer.toByteArray()
                runOnUiThread {
                    callback.success(
                        mapOf(
                            "bytes" to bytes,
                            "fileName" to fileName,
                            "mimeType" to mimeType,
                        ),
                    )
                }
            } catch (e: Exception) {
                runOnUiThread {
                    callback.error("READ_DOCUMENT_FAILED", e.message, null)
                }
            }
        }.start()
    }

    private fun hasContactsPermissions(): Boolean {
        val readGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.READ_CONTACTS,
        ) == PackageManager.PERMISSION_GRANTED
        val writeGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.WRITE_CONTACTS,
        ) == PackageManager.PERMISSION_GRANTED
        return readGranted && writeGranted
    }

    private fun normalizeDigits(raw: String): String =
        raw.filter { it.isDigit() }

    private fun findRawContactId(oldPhone: String, newPhone: String, oldName: String): Long? {
        val resolver = contentResolver
        val targetDigits = listOf(normalizeDigits(oldPhone), normalizeDigits(newPhone))
            .firstOrNull { it.isNotEmpty() }

        if (targetDigits != null) {
            val suffix = if (targetDigits.length > 9) {
                targetDigits.takeLast(9)
            } else {
                targetDigits
            }
            resolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.RAW_CONTACT_ID,
                    ContactsContract.CommonDataKinds.Phone.NUMBER,
                ),
                null,
                null,
                null,
            )?.use { cursor ->
                val rawIdx = cursor.getColumnIndex(
                    ContactsContract.CommonDataKinds.Phone.RAW_CONTACT_ID,
                )
                val numIdx = cursor.getColumnIndex(
                    ContactsContract.CommonDataKinds.Phone.NUMBER,
                )
                while (cursor.moveToNext()) {
                    val existing = normalizeDigits(cursor.getString(numIdx) ?: "")
                    if (existing.isNotEmpty() && existing.endsWith(suffix)) {
                        return cursor.getLong(rawIdx)
                    }
                }
            }
        }

        val trimmedName = oldName.trim()
        if (trimmedName.isNotEmpty()) {
            resolver.query(
                ContactsContract.Data.CONTENT_URI,
                arrayOf(ContactsContract.Data.RAW_CONTACT_ID),
                "${ContactsContract.Data.MIMETYPE} = ? AND lower(${ContactsContract.CommonDataKinds.StructuredName.DISPLAY_NAME}) = lower(?)",
                arrayOf(
                    ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE,
                    trimmedName,
                ),
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    return cursor.getLong(0)
                }
            }
        }

        return null
    }

    private fun updateOrCreatePhoneContact(
        oldName: String,
        oldPhone: String,
        newName: String,
        newPhone: String,
    ): String {
        if (!hasContactsPermissions()) {
            return "permission_denied"
        }

        val cleanName = newName.trim()
        val cleanPhone = newPhone.trim()
        if (cleanName.isEmpty()) {
            return "invalid_name"
        }

        val rawContactId = findRawContactId(oldPhone, cleanPhone, oldName)
        val ops = ArrayList<ContentProviderOperation>()

        if (rawContactId != null) {
            ops.add(
                ContentProviderOperation.newUpdate(ContactsContract.Data.CONTENT_URI)
                    .withSelection(
                        "${ContactsContract.Data.RAW_CONTACT_ID} = ? AND ${ContactsContract.Data.MIMETYPE} = ?",
                        arrayOf(
                            rawContactId.toString(),
                            ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE,
                        ),
                    )
                    .withValue(
                        ContactsContract.CommonDataKinds.StructuredName.DISPLAY_NAME,
                        cleanName,
                    )
                    .withValue(
                        ContactsContract.CommonDataKinds.StructuredName.GIVEN_NAME,
                        cleanName,
                    )
                    .build(),
            )

            if (cleanPhone.isNotEmpty()) {
                val hasPhoneRow = contentResolver.query(
                    ContactsContract.Data.CONTENT_URI,
                    arrayOf(ContactsContract.Data._ID),
                    "${ContactsContract.Data.RAW_CONTACT_ID} = ? AND ${ContactsContract.Data.MIMETYPE} = ?",
                    arrayOf(
                        rawContactId.toString(),
                        ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
                    ),
                    null,
                )?.use { it.moveToFirst() } ?: false

                if (hasPhoneRow) {
                    ops.add(
                        ContentProviderOperation.newUpdate(ContactsContract.Data.CONTENT_URI)
                            .withSelection(
                                "${ContactsContract.Data.RAW_CONTACT_ID} = ? AND ${ContactsContract.Data.MIMETYPE} = ?",
                                arrayOf(
                                    rawContactId.toString(),
                                    ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
                                ),
                            )
                            .withValue(
                                ContactsContract.CommonDataKinds.Phone.NUMBER,
                                cleanPhone,
                            )
                            .build(),
                    )
                } else {
                    ops.add(
                        ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                            .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawContactId)
                            .withValue(
                                ContactsContract.Data.MIMETYPE,
                                ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
                            )
                            .withValue(ContactsContract.CommonDataKinds.Phone.NUMBER, cleanPhone)
                            .withValue(
                                ContactsContract.CommonDataKinds.Phone.TYPE,
                                ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE,
                            )
                            .build(),
                    )
                }
            }

            contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)
            return "updated"
        }

        // Insert a new phone contact if it wasn't on the phone yet.
        ops.add(
            ContentProviderOperation.newInsert(ContactsContract.RawContacts.CONTENT_URI)
                .withValue(ContactsContract.RawContacts.ACCOUNT_TYPE, null)
                .withValue(ContactsContract.RawContacts.ACCOUNT_NAME, null)
                .build(),
        )
        ops.add(
            ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                .withValue(
                    ContactsContract.Data.MIMETYPE,
                    ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE,
                )
                .withValue(ContactsContract.CommonDataKinds.StructuredName.DISPLAY_NAME, cleanName)
                .withValue(ContactsContract.CommonDataKinds.StructuredName.GIVEN_NAME, cleanName)
                .build(),
        )
        if (cleanPhone.isNotEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(
                        ContactsContract.Data.MIMETYPE,
                        ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
                    )
                    .withValue(ContactsContract.CommonDataKinds.Phone.NUMBER, cleanPhone)
                    .withValue(
                        ContactsContract.CommonDataKinds.Phone.TYPE,
                        ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE,
                    )
                    .build(),
            )
        }
        contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)
        return "created"
    }
}
