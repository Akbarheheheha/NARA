package com.vibeplay.apk_musik

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.Visualizer
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sqrt

class MainActivity : AudioServiceActivity() {
    private val channelName = "com.vibeplay.apk_musik/scanner"
    private val visualizerChannelName = "com.vibeplay.apk_musik/visualizer"
    private val visualizerStreamName = "com.vibeplay.apk_musik/visualizer_stream"
    private val connectivityStreamName = "com.vibeplay.apk_musik/connectivity"
    private val recorderChannelName = "com.vibeplay.apk_musik/audio_recorder"
    private val permissionReqCode = 7701
    private val visualizerPermissionReqCode = 7702
    private val recorderPermissionReqCode = 7703
    private var pendingScanResult: MethodChannel.Result? = null
    private var pendingVisualizerSessionId: Int? = null
    private var pendingVisualizerResult: MethodChannel.Result? = null
    private var pendingRecorderResult: MethodChannel.Result? = null
    private var audioRecord: AudioRecord? = null
    private var recordingThread: Thread? = null
    @Volatile
    private var isRecordingAudio: Boolean = false
    private var recordedPcmStream: ByteArrayOutputStream? = null
    private val recorderSampleRate = 11025
    private var visualizer: Visualizer? = null
    private var visualizerSessionId: Int = -1
    private var visualizerCapturing: Boolean = false
    private var visualizerEventSink: EventChannel.EventSink? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private val widgetChannelName = "com.vibeplay.apk_musik/widget"
    private var widgetChannel: MethodChannel? = null
    private var pendingWidgetAction: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingWidgetAction = pendingWidgetAction ?: extractWidgetAction(intent)
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannelName).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takePendingAction" -> {
                        val action = pendingWidgetAction
                        pendingWidgetAction = null
                        result.success(action)
                    }
                    "setTheme" -> {
                        val theme = call.argument<String>("theme") ?: "light"
                        NaraWidgetProvider.prefs(this).edit().putString("theme", theme).apply()
                        NaraWidgetProvider.refreshAll(this)
                        result.success(null)
                    }
                    "setActions" -> {
                        val id = call.argument<Int>("id")
                        val actions = call.argument<List<String>>("actions")
                        if (id == null || actions == null) {
                            result.error("bad_args", "id and actions are required", null)
                        } else {
                            NaraWidgetProvider.prefs(this).edit()
                                .putString("actions_$id", actions.joinToString(",")).apply()
                            val mgr = android.appwidget.AppWidgetManager.getInstance(this)
                            NaraWidgetProvider.updateWidget(this, mgr, id)
                            result.success(null)
                        }
                    }
                    "setNowPlaying" -> {
                        NaraWidgetProvider.setNowPlaying(
                            this,
                            call.argument<Boolean>("active") ?: false,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("artist") ?: "",
                            call.argument<String>("artworkUrl") ?: "",
                            call.argument<String>("lyric") ?: "",
                            call.argument<Int>("progress") ?: 0,
                            call.argument<Boolean>("playing") ?: false
                        )
                        result.success(null)
                    }
                    "listWidgets" -> {
                        val list = NaraWidgetProvider.allIds(this).map { id ->
                            mapOf("id" to id, "actions" to NaraWidgetProvider.actionsFor(this, id))
                        }
                        result.success(list)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scanDeviceMusic" -> {
                        if (hasAudioPermission()) {
                            Thread {
                                val songs = queryMediaStoreAudio()
                                runOnUiThread { result.success(songs) }
                            }.start()
                        } else {
                            pendingScanResult = result
                            requestAudioPermission()
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, visualizerStreamName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    visualizerEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    visualizerEventSink = null
                    visualizerCapturing = false
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, visualizerChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val sessionId = call.argument<Int>("sessionId") ?: 0
                        if (hasRecordAudioPermission()) {
                            result.success(startVisualizer(sessionId))
                        } else {
                            pendingVisualizerSessionId = sessionId
                            pendingVisualizerResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                visualizerPermissionReqCode
                            )
                        }
                    }
                    "stop" -> {
                        visualizerCapturing = false
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, connectivityStreamName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    registerNetworkMonitor(events)
                }

                override fun onCancel(arguments: Any?) {
                    unregisterNetworkMonitor()
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, recorderChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecording" -> {
                        if (hasRecordAudioPermission()) {
                            result.success(startPcmRecording())
                        } else {
                            pendingRecorderResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                recorderPermissionReqCode
                            )
                        }
                    }
                    "stopRecording" -> {
                        Thread {
                            val wavPath = stopPcmRecordingAndSaveWav()
                            runOnUiThread { result.success(wavPath) }
                        }.start()
                    }
                    "cancelRecording" -> {
                        cancelPcmRecording()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun extractWidgetAction(intent: android.content.Intent?): String? {
        if (intent?.action != NaraWidgetProvider.INTENT_ACTION) return null
        val action = intent.getStringExtra(NaraWidgetProvider.EXTRA_ACTION)
        // Consume so a recreated activity does not replay the same tap.
        intent.action = null
        intent.removeExtra(NaraWidgetProvider.EXTRA_ACTION)
        return action
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = extractWidgetAction(intent) ?: return
        pendingWidgetAction = action
        try {
            widgetChannel?.invokeMethod("pendingAvailable", null)
        } catch (_: Exception) {
        }
    }

    private fun isNetworkConnected(cm: ConnectivityManager): Boolean {
        val active = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(active) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }

    private fun registerNetworkMonitor(events: EventChannel.EventSink?) {
        unregisterNetworkMonitor()
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        try {
            events?.success(isNetworkConnected(cm))
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    runOnUiThread { events?.success(true) }
                }

                override fun onLost(network: Network) {
                    runOnUiThread { events?.success(isNetworkConnected(cm)) }
                }

                override fun onUnavailable() {
                    runOnUiThread { events?.success(false) }
                }
            }
            cm.registerDefaultNetworkCallback(cb)
            networkCallback = cb
        } catch (_: Exception) {
        }
    }

    private fun unregisterNetworkMonitor() {
        val cb = networkCallback ?: return
        networkCallback = null
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        try {
            cm.unregisterNetworkCallback(cb)
        } catch (_: Exception) {
        }
    }

    private fun hasRecordAudioPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun startVisualizer(sessionId: Int): Boolean {
        val targetSession = if (sessionId > 0) sessionId else 0
        if (visualizer != null && visualizerSessionId == targetSession) {
            visualizerCapturing = true
            return true
        }
        releaseVisualizer()
        return try {
            val v = Visualizer(targetSession)
            val range = Visualizer.getCaptureSizeRange()
            val captureSize = range[1].coerceAtMost(256)
            v.captureSize = captureSize
            val rate = (Visualizer.getMaxCaptureRate() / 2).coerceAtLeast(10000)
            visualizerCapturing = true
            v.setDataCaptureListener(
                object : Visualizer.OnDataCaptureListener {
                    override fun onWaveFormDataCapture(
                        visualizer: Visualizer?,
                        waveform: ByteArray?,
                        samplingRate: Int
                    ) {
                    }

                    override fun onFftDataCapture(
                        visualizer: Visualizer?,
                        fft: ByteArray?,
                        samplingRate: Int
                    ) {
                        if (!visualizerCapturing || fft == null || fft.size < 4) return
                        val bands = computeFftBands(fft, 24)
                        runOnUiThread {
                            if (visualizerCapturing) {
                                visualizerEventSink?.success(bands)
                            }
                        }
                    }
                },
                rate,
                false,
                true
            )
            v.enabled = true
            visualizer = v
            visualizerSessionId = targetSession
            true
        } catch (_: Exception) {
            releaseVisualizer()
            false
        }
    }

    private fun releaseVisualizer() {
        visualizerCapturing = false
        try {
            visualizer?.enabled = false
            visualizer?.release()
        } catch (_: Exception) {
        } finally {
            visualizer = null
            visualizerSessionId = -1
        }
    }

    private fun computeFftBands(fft: ByteArray, bandCount: Int): List<Double> {
        val binCount = fft.size / 2
        if (binCount <= 1) return List(bandCount) { 0.0 }
        val result = ArrayList<Double>(bandCount)
        // Group bins roughly logarithmically from low bass to high frequencies.
        var prevEnd = 1
        for (b in 0 until bandCount) {
            val t = (b + 1).toDouble() / bandCount
            val rawEnd = (1 + (binCount - 1) * (t * t)).toInt()
            val start = prevEnd.coerceIn(1, binCount - 1)
            val end = rawEnd.coerceIn(start + 1, binCount)
            prevEnd = end

            var sumMag = 0.0
            var count = 0
            for (k in start until end) {
                val re = fft[2 * k].toDouble()
                val im = fft[2 * k + 1].toDouble()
                sumMag += hypot(re, im)
                count++
            }
            val avg = if (count > 0) sumMag / count else 0.0
            // Normalize & compress so quiet and loud passages both look lively.
            val normalized = min(1.0, sqrt(avg / 48.0))
            result.add(normalized)
        }
        return result
    }

    override fun onDestroy() {
        cancelPcmRecording()
        unregisterNetworkMonitor()
        releaseVisualizer()
        super.onDestroy()
    }

    private fun startPcmRecording(): Boolean {
        cancelPcmRecording()
        val minBuf = AudioRecord.getMinBufferSize(
            recorderSampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBuf <= 0) return false
        val bufferSize = minBuf.coerceAtLeast(4096)
        return try {
            val rec = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                recorderSampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferSize
            )
            if (rec.state != AudioRecord.STATE_INITIALIZED) {
                rec.release()
                return false
            }
            val pcmOut = ByteArrayOutputStream()
            recordedPcmStream = pcmOut
            audioRecord = rec
            isRecordingAudio = true
            rec.startRecording()

            recordingThread = Thread {
                val buf = ByteArray(bufferSize)
                while (isRecordingAudio) {
                    val read = rec.read(buf, 0, buf.size)
                    if (read > 0) {
                        synchronized(pcmOut) {
                            pcmOut.write(buf, 0, read)
                        }
                    }
                }
            }.apply { start() }
            true
        } catch (_: SecurityException) {
            cancelPcmRecording()
            false
        } catch (_: Exception) {
            cancelPcmRecording()
            false
        }
    }

    private fun stopPcmRecordingAndSaveWav(): String? {
        isRecordingAudio = false
        try {
            recordingThread?.join(1200)
        } catch (_: InterruptedException) {
        }
        recordingThread = null

        try {
            audioRecord?.stop()
        } catch (_: Exception) {
        }
        try {
            audioRecord?.release()
        } catch (_: Exception) {
        }
        audioRecord = null

        val pcmStream = recordedPcmStream
        recordedPcmStream = null
        val pcmBytes = if (pcmStream != null) {
            synchronized(pcmStream) { pcmStream.toByteArray() }
        } else {
            ByteArray(0)
        }
        if (pcmBytes.isEmpty()) return null

        return try {
            val outFile = File(cacheDir, "nara_recognize.wav")
            FileOutputStream(outFile).use { fos ->
                fos.write(buildWavHeader(pcmBytes.size, recorderSampleRate, 1, 16))
                fos.write(pcmBytes)
            }
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun cancelPcmRecording() {
        isRecordingAudio = false
        try {
            recordingThread?.join(500)
        } catch (_: InterruptedException) {
        }
        recordingThread = null
        try {
            audioRecord?.stop()
        } catch (_: Exception) {
        }
        try {
            audioRecord?.release()
        } catch (_: Exception) {
        }
        audioRecord = null
        recordedPcmStream = null
    }

    private fun buildWavHeader(
        pcmDataLen: Int,
        sampleRate: Int,
        channels: Int,
        bitsPerSample: Int
    ): ByteArray {
        val totalDataLen = pcmDataLen + 36
        val byteRate = sampleRate * channels * bitsPerSample / 8
        val blockAlign = channels * bitsPerSample / 8
        val header = ByteArray(44)
        header[0] = 'R'.code.toByte()
        header[1] = 'I'.code.toByte()
        header[2] = 'F'.code.toByte()
        header[3] = 'F'.code.toByte()
        header[4] = (totalDataLen and 0xff).toByte()
        header[5] = ((totalDataLen shr 8) and 0xff).toByte()
        header[6] = ((totalDataLen shr 16) and 0xff).toByte()
        header[7] = ((totalDataLen shr 24) and 0xff).toByte()
        header[8] = 'W'.code.toByte()
        header[9] = 'A'.code.toByte()
        header[10] = 'V'.code.toByte()
        header[11] = 'E'.code.toByte()
        header[12] = 'f'.code.toByte()
        header[13] = 'm'.code.toByte()
        header[14] = 't'.code.toByte()
        header[15] = ' '.code.toByte()
        header[16] = 16
        header[17] = 0
        header[18] = 0
        header[19] = 0
        header[20] = 1
        header[21] = 0
        header[22] = channels.toByte()
        header[23] = 0
        header[24] = (sampleRate and 0xff).toByte()
        header[25] = ((sampleRate shr 8) and 0xff).toByte()
        header[26] = ((sampleRate shr 16) and 0xff).toByte()
        header[27] = ((sampleRate shr 24) and 0xff).toByte()
        header[28] = (byteRate and 0xff).toByte()
        header[29] = ((byteRate shr 8) and 0xff).toByte()
        header[30] = ((byteRate shr 16) and 0xff).toByte()
        header[31] = ((byteRate shr 24) and 0xff).toByte()
        header[32] = blockAlign.toByte()
        header[33] = 0
        header[34] = bitsPerSample.toByte()
        header[35] = 0
        header[36] = 'd'.code.toByte()
        header[37] = 'a'.code.toByte()
        header[38] = 't'.code.toByte()
        header[39] = 'a'.code.toByte()
        header[40] = (pcmDataLen and 0xff).toByte()
        header[41] = ((pcmDataLen shr 8) and 0xff).toByte()
        header[42] = ((pcmDataLen shr 16) and 0xff).toByte()
        header[43] = ((pcmDataLen shr 24) and 0xff).toByte()
        return header
    }

    private fun requiredPermission(): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
    }

    private fun hasAudioPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            requiredPermission()
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestAudioPermission() {
        ActivityCompat.requestPermissions(
            this,
            arrayOf(requiredPermission()),
            permissionReqCode
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionReqCode) {
            val res = pendingScanResult
            pendingScanResult = null
            if (res != null) {
                if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                    Thread {
                        val songs = queryMediaStoreAudio()
                        runOnUiThread { res.success(songs) }
                    }.start()
                } else {
                    res.success(emptyList<Map<String, Any>>())
                }
            }
        } else if (requestCode == visualizerPermissionReqCode) {
            val res = pendingVisualizerResult
            val sessionId = pendingVisualizerSessionId ?: 0
            pendingVisualizerResult = null
            pendingVisualizerSessionId = null
            if (res != null) {
                if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                    res.success(startVisualizer(sessionId))
                } else {
                    res.success(false)
                }
            }
        } else if (requestCode == recorderPermissionReqCode) {
            val res = pendingRecorderResult
            pendingRecorderResult = null
            if (res != null) {
                if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                    res.success(startPcmRecording())
                } else {
                    res.success(false)
                }
            }
        }
    }

    private fun queryMediaStoreAudio(): List<Map<String, Any>> {
        val list = mutableListOf<Map<String, Any>>()
        val uri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATA
        )
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        val sortOrder = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"

        try {
            contentResolver.query(uri, projection, selection, null, sortOrder)?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                val durationCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                val dataCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)

                while (cursor.moveToNext()) {
                    val id = cursor.getLong(idCol)
                    val title = cursor.getString(titleCol) ?: "Tanpa Judul"
                    val rawArtist = cursor.getString(artistCol) ?: ""
                    val artist = if (rawArtist.isBlank() || rawArtist == "<unknown>") {
                        "Artis Tidak Diketahui"
                    } else {
                        rawArtist
                    }
                    val rawAlbum = cursor.getString(albumCol) ?: ""
                    val album = if (rawAlbum.isBlank() || rawAlbum == "<unknown>") {
                        "Musik Lokal"
                    } else {
                        rawAlbum
                    }
                    val durationMs = cursor.getLong(durationCol)
                    val path = cursor.getString(dataCol) ?: ""

                    // Skip extremely short notification sounds (< 5 seconds) or empty paths
                    if (path.isNotEmpty() && durationMs >= 5000L) {
                        list.add(
                            mapOf(
                                "id" to "device-$id",
                                "title" to title,
                                "artist" to artist,
                                "album" to album,
                                "durationMs" to durationMs,
                                "filePath" to path
                            )
                        )
                    }
                }
            }
        } catch (_: Exception) {
        }
        return list
    }
}
