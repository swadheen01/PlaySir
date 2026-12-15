package com.playsir.playsir

import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.media.RingtoneManager
import android.media.audiofx.Visualizer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.hypot
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow

/**
 * PlaySir's own platform code: file writes/deletes through MediaStore,
 * ringtone cutting and saving, Downloads export, the audio visualizer and the
 * home-screen widget bridge.
 */
class PlaySirNativePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {

    companion object {
        /** The plugin attached to the live engine, if the app is running. */
        @Volatile
        var current: PlaySirNativePlugin? = null
            private set

        private const val REQ_DELETE = 4101
        private const val REQ_WRITE = 4102
        private const val REQ_WRITE_SETTINGS = 4103
    }

    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var visualizerChannel: EventChannel
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var pendingResult: MethodChannel.Result? = null
    private var pendingAction: (() -> Unit)? = null
    private var pendingCancel: (() -> Unit)? = null

    private var visualizer: Visualizer? = null
    private var visualizerSink: EventChannel.EventSink? = null

    // ------------------------------------------------------------------------
    // Lifecycle
    // ------------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "playsir/native")
        channel.setMethodCallHandler(this)
        visualizerChannel = EventChannel(binding.binaryMessenger, "playsir/visualizer")
        visualizerChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                visualizerSink = events
            }

            override fun onCancel(arguments: Any?) {
                visualizerSink = null
                stopVisualizer()
            }
        })
        current = this
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        visualizerChannel.setStreamHandler(null)
        stopVisualizer()
        if (current === this) current = null
        // Without the app running, widget buttons can only open it.
        WidgetRenderer.setPlaying(context, false)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
    }

    /** Sends a widget button press to Dart (play/pause, next, previous). */
    fun sendWidgetAction(action: String) {
        main.post { channel.invokeMethod("widgetAction", action) }
    }

    // ------------------------------------------------------------------------
    // Method calls
    // ------------------------------------------------------------------------

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "deleteFiles" -> deleteFiles(call.argument<List<String>>("paths") ?: emptyList(), result)
            "writeFile" -> writeFile(call.argument<String>("target")!!, call.argument<String>("source")!!, result)
            "waveform" -> background(result) {
                AudioTools.waveform(call.argument<String>("path")!!, call.argument<Int>("buckets") ?: 120)
            }
            "cutAudio" -> background(result) {
                AudioTools.cut(
                    call.argument<String>("path")!!,
                    call.argument<Number>("startMs")!!.toLong(),
                    call.argument<Number>("endMs")!!.toLong(),
                    call.argument<Number>("fadeInMs")?.toLong() ?: 0L,
                    call.argument<Number>("fadeOutMs")?.toLong() ?: 0L,
                    call.argument<String>("outPath")!!,
                )
            }
            "saveRingtone" -> background(result) {
                saveRingtone(
                    call.argument<String>("path")!!,
                    call.argument<String>("title")!!,
                    call.argument<String>("type") ?: "ringtone",
                )
            }
            // Leave the app like the Home button: music keeps playing and the
            // app reopens where it was, without the splash.
            "moveToBack" -> result.success(activity?.moveTaskToBack(true) ?: false)
            "canWriteSettings" -> result.success(Build.VERSION.SDK_INT < 23 || Settings.System.canWrite(context))
            "requestWriteSettings" -> requestWriteSettings(result)
            "setDefaultSound" -> {
                try {
                    RingtoneManager.setActualDefaultRingtoneUri(
                        context,
                        soundType(call.argument<String>("type") ?: "ringtone"),
                        Uri.parse(call.argument<String>("uri")!!),
                    )
                    result.success(true)
                } catch (e: Exception) {
                    result.error("set_default_failed", e.message, null)
                }
            }
            "saveToDownloads" -> background(result) {
                saveToDownloads(
                    call.argument<String>("source")!!,
                    call.argument<String>("name")!!,
                    call.argument<String>("mime") ?: "application/octet-stream",
                )
            }
            "startVisualizer" -> result.success(startVisualizer(call.argument<Int>("sessionId") ?: 0))
            "stopVisualizer" -> {
                stopVisualizer(); result.success(null)
            }
            "updateWidget" -> {
                WidgetRenderer.save(
                    context,
                    title = call.argument<String>("title"),
                    artist = call.argument<String>("artist"),
                    artPath = call.argument<String>("artPath"),
                    playing = call.argument<Boolean>("playing") ?: false,
                )
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("failed", e.message ?: e.toString(), null) }
            }
        }
    }

    // ------------------------------------------------------------------------
    // MediaStore helpers
    // ------------------------------------------------------------------------

    /** The MediaStore entry of an audio file, searching every storage volume. */
    private fun mediaUriFor(path: String): Uri? {
        val collections = mutableListOf(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI)
        if (Build.VERSION.SDK_INT >= 29) {
            for (volume in MediaStore.getExternalVolumeNames(context)) {
                collections.add(MediaStore.Audio.Media.getContentUri(volume))
            }
        }
        for (collection in collections) {
            @Suppress("DEPRECATION")
            context.contentResolver.query(
                collection,
                arrayOf(MediaStore.Audio.Media._ID),
                "${MediaStore.Audio.Media.DATA} = ?",
                arrayOf(path),
                null,
            )?.use { c ->
                if (c.moveToFirst()) return ContentUris.withAppendedId(collection, c.getLong(0))
            }
        }
        return null
    }

    /** Runs [action] after the user approves [intentSender]-based consent. */
    private fun askUser(
        sender: android.content.IntentSender,
        requestCode: Int,
        result: MethodChannel.Result,
        action: () -> Unit,
        cancel: () -> Unit,
    ) {
        val act = activity
        if (act == null) {
            result.error("no_activity", "Open PlaySir to confirm this action", null)
            return
        }
        pendingResult = result
        pendingAction = action
        pendingCancel = cancel
        act.startIntentSenderForResult(sender, requestCode, null, 0, 0, 0)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_DELETE && requestCode != REQ_WRITE && requestCode != REQ_WRITE_SETTINGS) {
            return false
        }
        val action = pendingAction
        val cancel = pendingCancel
        pendingAction = null
        pendingCancel = null
        if (requestCode == REQ_WRITE_SETTINGS) {
            val result = pendingResult
            pendingResult = null
            result?.success(Build.VERSION.SDK_INT < 23 || Settings.System.canWrite(context))
            return true
        }
        if (resultCode == Activity.RESULT_OK) action?.invoke() else cancel?.invoke()
        return true
    }

    // ------------------------------------------------------------------------
    // Delete
    // ------------------------------------------------------------------------

    private fun deleteFiles(paths: List<String>, result: MethodChannel.Result) {
        val deleted = mutableListOf<String>()
        val needConsent = mutableMapOf<String, Uri>()
        for (path in paths) {
            val file = File(path)
            if (!file.exists()) {
                deleted.add(path); continue
            }
            if (Build.VERSION.SDK_INT >= 30) {
                val uri = mediaUriFor(path)
                if (uri != null) {
                    needConsent[path] = uri; continue
                }
            }
            if (file.delete()) {
                deleted.add(path)
            } else {
                mediaUriFor(path)?.let { uri ->
                    try {
                        if (context.contentResolver.delete(uri, null, null) > 0) deleted.add(path)
                    } catch (ignored: Exception) {
                    }
                }
            }
        }
        if (needConsent.isEmpty() || Build.VERSION.SDK_INT < 30) {
            result.success(deleted)
            return
        }
        val request = MediaStore.createDeleteRequest(context.contentResolver, needConsent.values.toList())
        askUser(request.intentSender, REQ_DELETE, result,
            action = {
                deleted.addAll(needConsent.keys.filter { !File(it).exists() })
                pendingResult?.success(deleted); pendingResult = null
            },
            cancel = { pendingResult?.success(deleted); pendingResult = null })
    }

    // ------------------------------------------------------------------------
    // Write (tag editor)
    // ------------------------------------------------------------------------

    /** Replaces [target]'s bytes with [source] (an edited copy in the cache). */
    private fun writeFile(target: String, source: String, result: MethodChannel.Result) {
        fun copyDirect(): Boolean = try {
            File(source).inputStream().use { input ->
                File(target).outputStream().use { output -> input.copyTo(output) }
            }
            true
        } catch (ignored: Exception) {
            false
        }

        fun copyToUri(uri: Uri): Boolean = try {
            context.contentResolver.openOutputStream(uri, "wt")!!.use { output ->
                File(source).inputStream().use { input -> input.copyTo(output) }
            }
            true
        } catch (ignored: Exception) {
            false
        }

        fun finish(ok: Boolean) {
            if (ok) MediaScannerConnection.scanFile(context, arrayOf(target), null, null)
            result.success(ok)
        }

        if (copyDirect()) return finish(true)
        val uri = mediaUriFor(target)
        if (uri == null) return finish(false)
        if (copyToUri(uri)) return finish(true)
        if (Build.VERSION.SDK_INT < 30) return finish(false)

        val request = MediaStore.createWriteRequest(context.contentResolver, listOf(uri))
        askUser(request.intentSender, REQ_WRITE, result,
            action = {
                pendingResult = null
                worker.execute {
                    val ok = copyToUri(uri)
                    main.post { finish(ok) }
                }
            },
            cancel = { pendingResult = null; result.success(false) })
    }

    // ------------------------------------------------------------------------
    // Ringtones
    // ------------------------------------------------------------------------

    private fun soundType(type: String) = when (type) {
        "notification" -> RingtoneManager.TYPE_NOTIFICATION
        "alarm" -> RingtoneManager.TYPE_ALARM
        else -> RingtoneManager.TYPE_RINGTONE
    }

    /** Copies a cut WAV into the shared Ringtones / Notifications / Alarms folder. */
    private fun saveRingtone(path: String, title: String, type: String): String {
        val folder = when (type) {
            "notification" -> Environment.DIRECTORY_NOTIFICATIONS
            "alarm" -> Environment.DIRECTORY_ALARMS
            else -> Environment.DIRECTORY_RINGTONES
        }
        val safeTitle = title.replace(Regex("[\\\\/:*?\"<>|]"), "_").take(80)
        val name = "$safeTitle.wav"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.TITLE, safeTitle)
            put(MediaStore.MediaColumns.MIME_TYPE, "audio/wav")
            put(MediaStore.Audio.Media.IS_RINGTONE, type == "ringtone")
            put(MediaStore.Audio.Media.IS_NOTIFICATION, type == "notification")
            put(MediaStore.Audio.Media.IS_ALARM, type == "alarm")
            put(MediaStore.Audio.Media.IS_MUSIC, false)
        }
        val resolver = context.contentResolver
        if (Build.VERSION.SDK_INT >= 29) {
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            values.put(MediaStore.MediaColumns.IS_PENDING, 1)
            val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = resolver.insert(collection, values) ?: throw IllegalStateException("Couldn't create the file")
            resolver.openOutputStream(uri)!!.use { out -> File(path).inputStream().use { it.copyTo(out) } }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return uri.toString()
        }
        @Suppress("DEPRECATION")
        val dir = Environment.getExternalStoragePublicDirectory(folder).apply { mkdirs() }
        val target = File(dir, name)
        File(path).copyTo(target, overwrite = true)
        @Suppress("DEPRECATION")
        values.put(MediaStore.MediaColumns.DATA, target.absolutePath)
        val uri = resolver.insert(MediaStore.Audio.Media.getContentUriForPath(target.absolutePath)!!, values)
            ?: throw IllegalStateException("Couldn't register the file")
        return uri.toString()
    }

    private fun requestWriteSettings(result: MethodChannel.Result) {
        val act = activity
        if (Build.VERSION.SDK_INT < 23 || Settings.System.canWrite(context)) {
            result.success(true); return
        }
        if (act == null) {
            result.success(false); return
        }
        pendingResult = result
        val intent = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:${context.packageName}"))
        act.startActivityForResult(intent, REQ_WRITE_SETTINGS)
    }

    // ------------------------------------------------------------------------
    // Backup export
    // ------------------------------------------------------------------------

    /** Saves a file into Downloads/PlaySir and returns where it went. */
    private fun saveToDownloads(source: String, name: String, mime: String): String {
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/PlaySir")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Couldn't create the file")
            resolver.openOutputStream(uri)!!.use { out -> File(source).inputStream().use { it.copyTo(out) } }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "Download/PlaySir/$name"
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "PlaySir")
        dir.mkdirs()
        val target = File(dir, name)
        File(source).copyTo(target, overwrite = true)
        MediaScannerConnection.scanFile(context, arrayOf(target.path), null, null)
        return "Download/PlaySir/$name"
    }

    // ------------------------------------------------------------------------
    // Visualizer
    // ------------------------------------------------------------------------

    private fun startVisualizer(sessionId: Int): Boolean {
        stopVisualizer()
        return try {
            val v = Visualizer(sessionId)
            v.captureSize = Visualizer.getCaptureSizeRange()[1].coerceAtMost(1024)
            v.setDataCaptureListener(object : Visualizer.OnDataCaptureListener {
                override fun onWaveFormDataCapture(vis: Visualizer?, waveform: ByteArray?, rate: Int) {}

                override fun onFftDataCapture(vis: Visualizer?, fft: ByteArray?, rate: Int) {
                    if (fft == null) return
                    val bars = fftToBars(fft, 48)
                    main.post { visualizerSink?.success(bars) }
                }
            }, Visualizer.getMaxCaptureRate(), false, true)
            v.enabled = true
            visualizer = v
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun stopVisualizer() {
        try {
            visualizer?.enabled = false
        } catch (ignored: Exception) {
        }
        visualizer?.release()
        visualizer = null
    }

    /** Log-spaced bar levels (0..1) from Visualizer FFT bytes. */
    private fun fftToBars(fft: ByteArray, count: Int): List<Double> {
        val bins = fft.size / 2
        val result = ArrayList<Double>(count)
        val minBin = 1.0
        val maxBin = (bins - 1).toDouble()
        for (i in 0 until count) {
            val from = (minBin * (maxBin / minBin).pow(i.toDouble() / count)).toInt()
            val to = max(from + 1, (minBin * (maxBin / minBin).pow((i + 1).toDouble() / count)).toInt())
            var peak = 0.0
            for (k in from until to.coerceAtMost(bins)) {
                val re = fft[2 * k].toDouble()
                val im = fft[2 * k + 1].toDouble()
                val mag = hypot(re, im)
                if (mag > peak) peak = mag
            }
            val db = 20 * log10(peak + 1)
            result.add((db / 42.0).coerceIn(0.0, 1.0))
        }
        return result
    }
}
