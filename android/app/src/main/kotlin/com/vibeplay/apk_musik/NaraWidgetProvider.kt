package com.vibeplay.apk_musik

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Bundle
import java.net.HttpURLConnection
import java.net.URL
import android.view.KeyEvent
import android.view.View
import android.widget.RemoteViews

/**
 * NARA Quick Actions home screen widget.
 *
 * Dua mode pada layout lebar (4x1):
 *  - idle    : deretan aksi cepat
 *  - playing : judul, baris lirik aktif, progress bar, prev / play-pause / next
 *
 * Config disimpan native (SharedPreferences "nara_widget_prefs"):
 *   actions_<appWidgetId> = id aksi dipisah koma, sesuai urutan tampil
 *   theme                 = "light" | "dark" (mengikuti pilihan di app)
 *   np_active / np_title / np_lyric / np_progress / np_playing = state now playing
 *     yang didorong dari Flutter (lihat MainActivity channel "setNowPlaying").
 */
class NaraWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (id in appWidgetIds) {
            updateWidget(context, appWidgetManager, id)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle?
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        updateWidget(context, appWidgetManager, appWidgetId)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val editor = prefs(context).edit()
        for (id in appWidgetIds) {
            editor.remove("actions_$id")
            editor.remove("page_$id")
        }
        editor.apply()
        super.onDeleted(context, appWidgetIds)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action != PAGE_ACTION) return
        val id = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        )
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return
        val page = intent.getIntExtra(EXTRA_PAGE, 0).coerceIn(0, 1)
        prefs(context).edit().putInt("page_$id", page).apply()
        updateWidget(context, AppWidgetManager.getInstance(context), id)
    }

    companion object {
        const val PREFS = "nara_widget_prefs"
        const val EXTRA_ACTION = "nara_widget_action"
        const val INTENT_ACTION = "com.vibeplay.apk_musik.WIDGET_ACTION"
        const val PAGE_ACTION = "com.vibeplay.apk_musik.WIDGET_PAGE"
        const val EXTRA_PAGE = "nara_widget_page"
        private const val MEDIA_RECEIVER = "com.ryanheise.audioservice.MediaButtonReceiver"

        val DEFAULT_ACTIONS = listOf("recognize", "shuffle_fav", "resume", "library")

        private class ActionSpec(val icon: Int, val label: Int)

        private val SPECS = mapOf(
            "recognize" to ActionSpec(R.drawable.ic_nara_recognize, R.string.nara_action_recognize),
            "shuffle_fav" to ActionSpec(R.drawable.ic_nara_shuffle, R.string.nara_action_shuffle_fav),
            "resume" to ActionSpec(R.drawable.ic_nara_resume, R.string.nara_action_resume),
            "library" to ActionSpec(R.drawable.ic_nara_library, R.string.nara_action_library),
            "mix" to ActionSpec(R.drawable.ic_nara_mix, R.string.nara_action_mix),
            "recent" to ActionSpec(R.drawable.ic_nara_recent, R.string.nara_action_recent)
        )

        private val SLOT_IDS = intArrayOf(
            R.id.nara_slot_1, R.id.nara_slot_2, R.id.nara_slot_3,
            R.id.nara_slot_4, R.id.nara_slot_5, R.id.nara_slot_6
        )
        private val ICON_IDS = intArrayOf(
            R.id.nara_slot_1_icon, R.id.nara_slot_2_icon, R.id.nara_slot_3_icon,
            R.id.nara_slot_4_icon, R.id.nara_slot_5_icon, R.id.nara_slot_6_icon
        )
        private val LABEL_IDS = intArrayOf(
            R.id.nara_slot_1_label, R.id.nara_slot_2_label, R.id.nara_slot_3_label,
            R.id.nara_slot_4_label, R.id.nara_slot_5_label, R.id.nara_slot_6_label
        )

        fun prefs(context: Context) =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun allIds(context: Context): IntArray {
            val mgr = AppWidgetManager.getInstance(context)
            return mgr.getAppWidgetIds(ComponentName(context, NaraWidgetProvider::class.java))
        }

        fun refreshAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            for (id in allIds(context)) updateWidget(context, mgr, id)
        }

        fun actionsFor(context: Context, id: Int): List<String> {
            val raw = prefs(context).getString("actions_$id", null)
            val list = raw?.split(",")?.map { it.trim() }?.filter { SPECS.containsKey(it) }
            return if (list.isNullOrEmpty()) DEFAULT_ACTIONS else list.distinct()
        }

        /** Dipanggil dari MainActivity saat Flutter mendorong state now playing. */
        fun setNowPlaying(
            context: Context,
            active: Boolean,
            title: String,
            artist: String,
            artworkUrl: String,
            lyric: String,
            progress: Int,
            playing: Boolean
        ) {
            prefs(context).edit()
                .putBoolean("np_active", active)
                .putString("np_title", title)
                .putString("np_artist", artist)
                .putString("np_artwork", artworkUrl)
                .putString("np_lyric", lyric)
                .putInt("np_progress", progress.coerceIn(0, 1000))
                .putBoolean("np_playing", playing)
                .apply()
            ensureCover(context, if (active) artworkUrl else "")
            refreshAll(context)
        }

        private class LayoutSpec(
            val layoutId: Int,
            val maxSlots: Int,
            val wide: Boolean,
            val pages: Boolean = false
        )

        /** Cells -> approximate dp, per the Android launcher formula (70n - 30). */
        private fun layoutFor(minWidthDp: Int, minHeightDp: Int): LayoutSpec {
            val cols = ((minWidthDp + 30) / 70).coerceAtLeast(1)
            val rows = ((minHeightDp + 30) / 70).coerceAtLeast(1)
            return when {
                cols >= 3 && rows >= 2 -> LayoutSpec(R.layout.nara_widget_pages, 4, false, true)
                cols >= 3 && rows < 2 -> LayoutSpec(R.layout.nara_widget_wide, 4, true)
                rows >= 2 -> LayoutSpec(R.layout.nara_widget_2x2, 4, false)
                else -> LayoutSpec(R.layout.nara_widget_2x1, 2, false)
            }
        }

        fun updateWidget(context: Context, mgr: AppWidgetManager, id: Int) {
            val opts = mgr.getAppWidgetOptions(id)
            val minW = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
            val minH = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 40)
            val spec = layoutFor(minW, minH)

            val p = prefs(context)
            val dark = p.getString("theme", "light") == "dark"
            val ink = if (dark) 0xFFF4F4F0.toInt() else 0xFF171717.toInt()
            val bg = if (dark) R.drawable.nara_widget_bg_dark else R.drawable.nara_widget_bg_light
            val btn = if (dark) R.drawable.nara_widget_btn_dark else R.drawable.nara_widget_btn_light

            val views = RemoteViews(context.packageName, spec.layoutId)
            views.setInt(R.id.nara_root, "setBackgroundResource", bg)

            val playingMode = spec.wide &&
                p.getBoolean("np_active", false) &&
                !p.getString("np_title", "").isNullOrBlank()

            if (spec.wide) {
                views.setViewVisibility(R.id.nara_idle_group, if (playingMode) View.GONE else View.VISIBLE)
                views.setViewVisibility(R.id.nara_playing_group, if (playingMode) View.VISIBLE else View.GONE)
            }

            if (spec.pages) {
                bindPages(context, views, id, dark, ink, btn, minW)
            } else if (playingMode) {
                bindPlaying(context, views, id, dark, ink)
            } else {
                bindActions(context, views, id, spec.maxSlots, dark, ink, btn)
            }
            mgr.updateAppWidget(id, views)
        }

        @Volatile private var coverUrl: String = ""
        @Volatile private var coverBitmap: Bitmap? = null
        @Volatile private var coverFetching: String = ""

        /** Unduh cover di thread latar lalu segarkan widget. Hanya http(s). */
        private fun ensureCover(context: Context, url: String) {
            if (url.isBlank() || !url.startsWith("http")) {
                coverUrl = ""
                coverBitmap = null
                return
            }
            if (url == coverUrl || url == coverFetching) return
            coverFetching = url
            val app = context.applicationContext
            Thread {
                var bmp: Bitmap? = null
                try {
                    val conn = URL(url).openConnection() as HttpURLConnection
                    conn.connectTimeout = 8000
                    conn.readTimeout = 8000
                    conn.inputStream.use { stream ->
                        val raw = BitmapFactory.decodeStream(stream)
                        if (raw != null) {
                            val side = minOf(raw.width, raw.height)
                            val square = Bitmap.createBitmap(
                                raw, (raw.width - side) / 2, (raw.height - side) / 2, side, side
                            )
                            bmp = Bitmap.createScaledBitmap(square, 192, 192, true)
                        }
                    }
                    conn.disconnect()
                } catch (_: Exception) {
                    bmp = null
                }
                if (coverFetching == url) {
                    coverUrl = if (bmp != null) url else ""
                    coverBitmap = bmp
                    coverFetching = ""
                    refreshAll(app)
                }
            }.start()
        }

        private fun dp(context: Context, v: Int): Int =
            (v * context.resources.displayMetrics.density).toInt()

        /** Layout dua halaman: halaman 0 = musik, halaman 1 = aksi cepat. */
        private fun bindPages(
            context: Context,
            views: RemoteViews,
            id: Int,
            dark: Boolean,
            ink: Int,
            btn: Int,
            minW: Int
        ) {
            val page = prefs(context).getInt("page_$id", 0).coerceIn(0, 1)
            views.setViewVisibility(R.id.nara_page_music, if (page == 0) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.nara_page_actions, if (page == 1) View.VISIBLE else View.GONE)

            bindMusicPage(context, views, id, dark, ink, minW)
            bindActions(context, views, id, 4, dark, ink, btn)

            val dim = (ink and 0x00FFFFFF) or (0x55 shl 24)
            val dots = intArrayOf(R.id.nara_dot_1, R.id.nara_dot_2)
            for (i in dots.indices) {
                val on = i == page
                views.setInt(dots[i], "setColorFilter", if (on) ink else dim)
                views.setViewPadding(
                    dots[i],
                    dp(context, if (on) 8 else 9),
                    dp(context, if (on) 4 else 5),
                    dp(context, if (on) 8 else 9),
                    dp(context, if (on) 4 else 5)
                )
                views.setOnClickPendingIntent(dots[i], pagePending(context, id, i))
            }
        }

        private fun bindMusicPage(
            context: Context,
            views: RemoteViews,
            id: Int,
            dark: Boolean,
            ink: Int,
            minW: Int
        ) {
            val p = prefs(context)
            val active = p.getBoolean("np_active", false) &&
                !p.getString("np_title", "").isNullOrBlank()
            val playing = active && p.getBoolean("np_playing", false)
            val progress = if (active) p.getInt("np_progress", 0) else 0
            val title = if (active) {
                p.getString("np_title", "").orEmpty()
            } else {
                context.getString(R.string.nara_np_empty)
            }
            val artist = if (active) p.getString("np_artist", "").orEmpty() else ""

            val cover = coverBitmap
            if (active && minW >= 250 && cover != null && coverUrl == p.getString("np_artwork", "")) {
                views.setImageViewBitmap(R.id.nara_np_cover, cover)
                views.setViewVisibility(R.id.nara_np_cover, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.nara_np_cover, View.GONE)
            }

            views.setTextViewText(R.id.nara_np_title, title)
            views.setTextColor(R.id.nara_np_title, ink)
            views.setTextViewText(R.id.nara_np_artist, artist)
            views.setTextColor(R.id.nara_np_artist, ink)
            views.setViewVisibility(R.id.nara_np_artist, if (artist.isBlank()) View.GONE else View.VISIBLE)

            views.setViewVisibility(R.id.nara_np_progress_light, if (dark) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.nara_np_progress_dark, if (dark) View.VISIBLE else View.GONE)
            views.setProgressBar(R.id.nara_np_progress_light, 1000, progress, false)
            views.setProgressBar(R.id.nara_np_progress_dark, 1000, progress, false)

            val playBg = if (dark) R.drawable.nara_widget_primary_dark else R.drawable.nara_widget_primary_light
            val playInk = if (dark) 0xFF202020.toInt() else 0xFFF7F6F2.toInt()
            views.setInt(R.id.nara_np_play, "setBackgroundResource", playBg)
            views.setImageViewResource(
                R.id.nara_np_play,
                if (playing) R.drawable.ic_nara_pause else R.drawable.ic_nara_play
            )
            views.setInt(R.id.nara_np_play, "setColorFilter", playInk)
            views.setInt(R.id.nara_np_prev, "setColorFilter", ink)
            views.setInt(R.id.nara_np_next, "setColorFilter", ink)

            views.setOnClickPendingIntent(
                R.id.nara_np_prev,
                mediaKeyPending(context, id * 10 + 7, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
            )
            views.setOnClickPendingIntent(
                R.id.nara_np_play,
                mediaKeyPending(context, id * 10 + 8, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            )
            views.setOnClickPendingIntent(
                R.id.nara_np_next,
                mediaKeyPending(context, id * 10 + 9, KeyEvent.KEYCODE_MEDIA_NEXT)
            )
            views.setOnClickPendingIntent(
                R.id.nara_np_info,
                pendingFor(context, id, 5, "resume")
            )
        }

        private fun pagePending(context: Context, widgetId: Int, page: Int): PendingIntent {
            val intent = Intent(context, NaraWidgetProvider::class.java).apply {
                action = PAGE_ACTION
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                putExtra(EXTRA_PAGE, page)
            }
            return PendingIntent.getBroadcast(
                context,
                100000 + widgetId * 2 + page,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun bindActions(
            context: Context,
            views: RemoteViews,
            id: Int,
            maxSlots: Int,
            dark: Boolean,
            ink: Int,
            btn: Int
        ) {
            val actions = actionsFor(context, id).take(maxSlots)
            for (i in 0 until maxSlots) {
                val slot = SLOT_IDS[i]
                val actionId = actions.getOrNull(i)
                val spec = actionId?.let { SPECS[it] }
                if (spec == null) {
                    views.setViewVisibility(slot, View.INVISIBLE)
                    continue
                }
                views.setViewVisibility(slot, View.VISIBLE)
                val primary = i == 0
                val slotBg = if (primary) {
                    if (dark) R.drawable.nara_widget_primary_dark else R.drawable.nara_widget_primary_light
                } else btn
                val itemInk = if (primary) {
                    if (dark) 0xFF202020.toInt() else 0xFFF7F6F2.toInt()
                } else ink
                views.setInt(slot, "setBackgroundResource", slotBg)
                views.setImageViewResource(ICON_IDS[i], spec.icon)
                views.setInt(ICON_IDS[i], "setColorFilter", itemInk)
                views.setTextViewText(LABEL_IDS[i], context.getString(spec.label))
                views.setTextColor(LABEL_IDS[i], itemInk)
                views.setOnClickPendingIntent(slot, pendingFor(context, id, i, actionId))
            }
        }

        private fun bindPlaying(
            context: Context,
            views: RemoteViews,
            id: Int,
            dark: Boolean,
            ink: Int
        ) {
            val p = prefs(context)
            val playing = p.getBoolean("np_playing", false)
            val progress = p.getInt("np_progress", 0)
            val lyric = p.getString("np_lyric", "").orEmpty()

            val artist = p.getString("np_artist", "").orEmpty()
            views.setTextViewText(R.id.nara_np_title, p.getString("np_title", ""))
            views.setTextColor(R.id.nara_np_title, ink)
            views.setTextViewText(R.id.nara_np_artist, artist)
            views.setTextColor(R.id.nara_np_artist, ink)
            views.setViewVisibility(R.id.nara_np_artist, if (artist.isBlank()) View.GONE else View.VISIBLE)
            views.setTextViewText(R.id.nara_np_lyric, lyric)
            views.setTextColor(R.id.nara_np_lyric, ink)
            views.setViewVisibility(R.id.nara_np_lyric, if (lyric.isBlank()) View.GONE else View.VISIBLE)

            views.setViewVisibility(R.id.nara_np_progress_light, if (dark) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.nara_np_progress_dark, if (dark) View.VISIBLE else View.GONE)
            views.setProgressBar(R.id.nara_np_progress_light, 1000, progress, false)
            views.setProgressBar(R.id.nara_np_progress_dark, 1000, progress, false)

            val playBg = if (dark) R.drawable.nara_widget_primary_dark else R.drawable.nara_widget_primary_light
            val playInk = if (dark) 0xFF202020.toInt() else 0xFFF7F6F2.toInt()
            views.setInt(R.id.nara_np_play, "setBackgroundResource", playBg)
            views.setImageViewResource(
                R.id.nara_np_play,
                if (playing) R.drawable.ic_nara_pause else R.drawable.ic_nara_play
            )
            views.setInt(R.id.nara_np_play, "setColorFilter", playInk)
            views.setInt(R.id.nara_np_prev, "setColorFilter", ink)
            views.setInt(R.id.nara_np_next, "setColorFilter", ink)

            views.setOnClickPendingIntent(
                R.id.nara_np_prev,
                mediaKeyPending(context, id * 10 + 7, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
            )
            views.setOnClickPendingIntent(
                R.id.nara_np_play,
                mediaKeyPending(context, id * 10 + 8, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            )
            views.setOnClickPendingIntent(
                R.id.nara_np_next,
                mediaKeyPending(context, id * 10 + 9, KeyEvent.KEYCODE_MEDIA_NEXT)
            )
            // Ketuk area judul/lirik membuka Now Playing lewat aksi "resume".
            views.setOnClickPendingIntent(
                R.id.nara_np_info,
                pendingFor(context, id, 5, "resume")
            )
        }

        /** Kirim media key ke audio_service tanpa membuka app. */
        private fun mediaKeyPending(context: Context, requestCode: Int, keyCode: Int): PendingIntent {
            val intent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                component = ComponentName(context.packageName, MEDIA_RECEIVER)
                putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
            }
            return PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun pendingFor(
            context: Context,
            widgetId: Int,
            slot: Int,
            actionId: String
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = INTENT_ACTION
                putExtra(EXTRA_ACTION, actionId)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            return PendingIntent.getActivity(
                context,
                widgetId * 10 + slot,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }
}
