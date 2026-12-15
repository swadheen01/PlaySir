package com.playsir.playsir

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import android.widget.RemoteViews
import java.io.File

/** Home-screen widget: cover, title, artist and previous / play-pause / next. */
class PlaySirWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        // A fresh process means nothing is playing any more.
        if (PlaySirNativePlugin.current == null) WidgetRenderer.setPlaying(context, false, render = false)
        WidgetRenderer.render(context)
    }
}

/**
 * Widget button presses. While the app runs they go straight to the player
 * (through Dart); otherwise the app is opened.
 */
class WidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.getStringExtra(WidgetRenderer.EXTRA_ACTION) ?: return
        val plugin = PlaySirNativePlugin.current
        if (plugin != null) {
            plugin.sendWidgetAction(action)
        } else {
            val launch = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(launch)
            } catch (ignored: Exception) {
                // Background launch blocked by the system; the cover tap still opens the app.
            }
        }
    }
}

object WidgetRenderer {
    const val EXTRA_ACTION = "action"
    private const val PREFS = "playsir_widget"

    fun save(context: Context, title: String?, artist: String?, artPath: String?, playing: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("title", title)
            .putString("artist", artist)
            .putString("art", artPath)
            .putBoolean("playing", playing)
            .apply()
        render(context)
    }

    fun setPlaying(context: Context, playing: Boolean, render: Boolean = true) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean("playing", playing).apply()
        if (render) render(context)
    }

    fun render(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val component = ComponentName(context, PlaySirWidgetProvider::class.java)
        val ids = manager.getAppWidgetIds(component)
        if (ids.isEmpty()) return

        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val title = prefs.getString("title", null)
        val artist = prefs.getString("artist", null)
        val art = prefs.getString("art", null)
        val playing = prefs.getBoolean("playing", false)

        val views = RemoteViews(context.packageName, R.layout.playsir_widget)
        views.setTextViewText(R.id.widget_title, title ?: "PlaySir")
        views.setTextViewText(R.id.widget_artist, if (title == null) "Tap to open your music" else artist ?: "")
        views.setImageViewResource(
            R.id.widget_play,
            if (playing) R.drawable.widget_ic_pause else R.drawable.widget_ic_play,
        )
        val bitmap = art?.let { loadRounded(it, 192) }
        if (bitmap != null) {
            views.setImageViewBitmap(R.id.widget_art, bitmap)
        } else {
            views.setImageViewResource(R.id.widget_art, R.drawable.widget_art_placeholder)
        }
        val controls = if (title == null) View.GONE else View.VISIBLE
        views.setViewVisibility(R.id.widget_prev, controls)
        views.setViewVisibility(R.id.widget_next, controls)

        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        views.setOnClickPendingIntent(R.id.widget_root, open)
        views.setOnClickPendingIntent(R.id.widget_art, open)
        views.setOnClickPendingIntent(R.id.widget_prev, button(context, "previous", 1))
        views.setOnClickPendingIntent(R.id.widget_play, button(context, "playPause", 2))
        views.setOnClickPendingIntent(R.id.widget_next, button(context, "next", 3))
        manager.updateAppWidget(ids, views)
    }

    private fun button(context: Context, action: String, code: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context, code,
            Intent(context, WidgetActionReceiver::class.java).putExtra(EXTRA_ACTION, action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Decodes cover art small enough for a widget, with rounded corners. */
    private fun loadRounded(path: String, size: Int): Bitmap? {
        if (!File(path).exists()) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= size && bounds.outHeight / (sample * 2) >= size) sample *= 2
            val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
                ?: return null
            val scaled = Bitmap.createScaledBitmap(source, size, size, true)
            val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            }
            Canvas(out).drawRoundRect(RectF(0f, 0f, size.toFloat(), size.toFloat()), size * 0.22f, size * 0.22f, paint)
            out
        } catch (ignored: Exception) {
            null
        }
    }
}
