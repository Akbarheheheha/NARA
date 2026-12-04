package com.vibeplay.apk_musik

import android.Manifest
import android.content.pm.PackageManager
import android.media.audiofx.Visualizer
import android.os.Build
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sqrt

class MainActivity : AudioServiceActivity() {
    private val channelName = "com.vibeplay.apk_musik/scanner"
    private val visualizerChannelName = "com.vibeplay.apk_musik/visualizer"
    private val visualizerStreamName = "com.vibeplay.apk_musik/visualizer_stream"
    private val permissionReqCode = 7701
    private val visualizerPermissionReqCode = 7702
    private var pendingScanResult: MethodChannel.Result? = null
    private var pendingVisualizerSessionId: Int? = null
    private var pendingVisualizerResult: MethodChannel.Result? = null
    private var visualizer: Visualizer? = null
    private var visualizerSessionId: Int = -1
    private var visualizerCapturing: Boolean = false
    private var visualizerEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        releaseVisualizer()
        super.onDestroy()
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
