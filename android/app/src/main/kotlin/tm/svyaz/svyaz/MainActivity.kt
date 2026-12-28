package tm.svyaz.svyaz

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CallLog
import android.provider.ContactsContract
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Всё, что умеет только сам телефон: звонок, другие приложения, журнал, файлы. */
class MainActivity : FlutterActivity() {
    private var nextCode = 100
    private val activityWaiters = mutableMapOf<Int, (Intent?) -> Unit>()
    private val permissionWaiters = mutableMapOf<Int, (Boolean) -> Unit>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "svyaz").setMethodCallHandler { call, result ->
            try {
                handle(call, result)
            } catch (e: Exception) {
                result.error("failed", e.javaClass.simpleName, null)
            }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "load" -> result.success(if (store().baseFile.exists()) store().openRead().use { it.readBytes().decodeToString() } else null)
            "save" -> {
                save(call.arguments as String)
                result.success(null)
            }
            "call" -> phoneCall(call.arguments as String, result)
            "open" -> open(call.argument<String>("kind")!!, call.argument<String>("target")!!, call.argument<String>("digits")!!, result)
            "pickPhone" -> pickPhone(result)
            "calls" -> calls(call.arguments as Int, result)
            "saveFile" -> saveFile(call.argument<String>("name")!!, call.argument<String>("text")!!, result)
            "openFile" -> openFile(result)
            else -> result.notImplemented()
        }
    }

    // ---- Данные приложения ----

    private fun store() = AtomicFile(File(filesDir, "data.json"))

    private fun save(text: String) {
        val file = store()
        val out = file.startWrite()
        try {
            out.write(text.encodeToByteArray())
            file.finishWrite(out)
        } catch (e: Exception) {
            file.failWrite(out)
            throw e
        }
    }

    // ---- Звонок ----

    private fun phoneCall(phone: String, result: MethodChannel.Result) {
        withPermission(Manifest.permission.CALL_PHONE) { granted ->
            val action = if (granted) Intent.ACTION_CALL else Intent.ACTION_DIAL
            result.success(start(Intent(action, Uri.fromParts("tel", phone, null))))
        }
    }

    // ---- Другие приложения ----

    /** Ответ: ok — открыто, app — открыто только приложение и номер скопирован, none — открыть нечем. */
    private fun open(kind: String, target: String, digits: String, result: MethodChannel.Result) {
        when (kind) {
            "sms" -> result.success(answer(start(Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", target, null)))))
            "wa" -> result.success(answer(whatsapp(digits)))
            "tg" -> result.success(answer(view("tg://resolve?phone=$digits") || view("https://t.me/+$digits")))
            "imo" -> withPermission(Manifest.permission.READ_CONTACTS) { granted ->
                val found = granted && openContactRow(target) { "imo" in it && "call" !in it }
                result.success(if (found) "ok" else launch(IMO, target))
            }
            "vid" -> withPermission(Manifest.permission.READ_CONTACTS) { granted ->
                val found = granted && openContactRow(target) { it.endsWith("whatsapp.video.call") }
                result.success(answer(found || whatsapp(digits)))
            }
            "mail" -> result.success(answer(start(Intent(Intent.ACTION_SENDTO, Uri.fromParts("mailto", target, null)))))
            "ig" -> result.success(answer(view(link(target, "https://www.instagram.com/"))))
            "fb" -> result.success(answer(view(link(target, "https://www.facebook.com/"))))
            "map" -> result.success(answer(view(if (isLink(target)) link(target, "") else "geo:0,0?q=" + Uri.encode(target))))
            "web" -> result.success(answer(view(link(target, "https://"))))
            else -> result.success("none")
        }
    }

    private fun answer(ok: Boolean) = if (ok) "ok" else "none"

    private fun isLink(text: String) = text.startsWith("https://", true) || text.startsWith("http://", true)

    private fun link(text: String, base: String) = if (isLink(text)) text else base + text.removePrefix("@")

    private fun start(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: Exception) {
        false
    }

    private fun view(url: String, app: String? = null) =
        start(Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply { if (app != null) setPackage(app) })

    private fun whatsapp(digits: String) =
        WHATSAPP.any { view("whatsapp://send?phone=$digits", it) } || view("https://wa.me/$digits")

    private fun launch(apps: List<String>, phone: String): String {
        for (app in apps) {
            val intent = packageManager.getLaunchIntentForPackage(app) ?: continue
            getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("", phone))
            if (start(intent)) return "app"
        }
        return "none"
    }

    /** Мессенджеры добавляют в телефонную книгу свои строки. Если такая есть, она открывает нужного человека. */
    private fun openContactRow(phone: String, fits: (String) -> Boolean): Boolean {
        val lookup = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(phone))
        val ids = mutableListOf<Long>()
        contentResolver.query(lookup, arrayOf(ContactsContract.PhoneLookup._ID), null, null, null)?.use {
            while (it.moveToNext()) ids.add(it.getLong(0))
        }
        for (id in ids.distinct()) {
            contentResolver.query(
                ContactsContract.Data.CONTENT_URI,
                arrayOf(ContactsContract.Data._ID, ContactsContract.Data.MIMETYPE),
                "${ContactsContract.Data.CONTACT_ID}=?", arrayOf("$id"), null,
            )?.use {
                while (it.moveToNext()) {
                    val type = it.getString(1) ?: continue
                    if (!fits(type.lowercase())) continue
                    val uri = ContentUris.withAppendedId(ContactsContract.Data.CONTENT_URI, it.getLong(0))
                    if (start(Intent(Intent.ACTION_VIEW).setDataAndType(uri, type))) return true
                }
            }
        }
        return false
    }

    // ---- Телефонная книга и журнал ----

    private fun pickPhone(result: MethodChannel.Result) {
        val phones = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        forResult(Intent(Intent.ACTION_PICK, phones), result) { data ->
            val uri = data?.data
            val columns = arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER)
            val picked = uri?.let {
                contentResolver.query(it, columns, null, null, null)?.use { c ->
                    if (c.moveToFirst()) mapOf("name" to c.getString(0), "phone" to c.getString(1)) else null
                }
            }
            result.success(picked)
        }
    }

    /** Исходящие звонки за последние дни. null — доступ не дали. */
    private fun calls(days: Int, result: MethodChannel.Result) {
        withPermission(Manifest.permission.READ_CALL_LOG) { granted ->
            if (!granted) {
                result.success(null)
                return@withPermission
            }
            val since = System.currentTimeMillis() - days * 24L * 60 * 60 * 1000
            val list = mutableListOf<Map<String, String?>>()
            contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.CACHED_NAME),
                "${CallLog.Calls.DATE}>? AND ${CallLog.Calls.TYPE}=?",
                arrayOf("$since", "${CallLog.Calls.OUTGOING_TYPE}"),
                "${CallLog.Calls.DATE} DESC",
            )?.use {
                while (it.moveToNext()) list.add(mapOf("number" to it.getString(0), "name" to it.getString(1)))
            }
            result.success(list)
        }
    }

    // ---- Файл с копией ----

    private fun saveFile(name: String, text: String, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/json").putExtra(Intent.EXTRA_TITLE, name)
        forResult(intent, result) { data ->
            val uri = data?.data
            if (uri == null) {
                result.success(false)
            } else {
                contentResolver.openOutputStream(uri, "wt")!!.use { it.write(text.encodeToByteArray()) }
                result.success(true)
            }
        }
    }

    private fun openFile(result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
        forResult(intent, result) { data ->
            result.success(data?.data?.let { uri -> contentResolver.openInputStream(uri)!!.use { it.readBytes().decodeToString() } })
        }
    }

    // ---- Ожидание ответа Android ----

    private fun forResult(intent: Intent, result: MethodChannel.Result, done: (Intent?) -> Unit) {
        val code = nextCode++
        activityWaiters[code] = { data ->
            try {
                done(data)
            } catch (e: Exception) {
                result.error("failed", e.javaClass.simpleName, null)
            }
        }
        try {
            startActivityForResult(intent, code)
        } catch (e: Exception) {
            activityWaiters.remove(code)
            result.error("failed", e.javaClass.simpleName, null)
        }
    }

    private fun withPermission(permission: String, done: (Boolean) -> Unit) {
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            done(true)
            return
        }
        val code = nextCode++
        permissionWaiters[code] = done
        requestPermissions(arrayOf(permission), code)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        activityWaiters.remove(requestCode)?.invoke(if (resultCode == Activity.RESULT_OK) data else null)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        permissionWaiters.remove(requestCode)?.invoke(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    private companion object {
        val WHATSAPP = listOf("com.whatsapp", "com.whatsapp.w4b")
        val IMO = listOf("com.imo.android.imoim", "com.imo.android.imoimbeta", "com.imo.android.imoimhd")
    }
}
