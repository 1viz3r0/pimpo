package com.pimpo.pimpo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * v0.9.5 24/7 keep-alive foreground service.
 *
 * Uses REMOTE_MESSAGING + MEDIA_PLAYBACK while playing + LOCATION only when
 * granted. Never uses dataSync. START_STICKY so Android restarts it if killed.
 */
class PimpoKeepAliveService : Service() {
    companion object {
        const val ACTION_START = "com.pimpo.pimpo.keepalive.START"
        const val ACTION_UPDATE_MEDIA = "com.pimpo.pimpo.keepalive.UPDATE_MEDIA"
        const val ACTION_STOP = "com.pimpo.pimpo.keepalive.STOP"
        const val ACTION_SCREEN_SHARE = "com.pimpo.pimpo.keepalive.SCREEN_SHARE"
        const val ACTION_START_PROJECTION = "com.pimpo.pimpo.keepalive.START_PROJECTION"
        const val ACTION_STOP_PROJECTION = "com.pimpo.pimpo.keepalive.STOP_PROJECTION"
        const val ACTION_MEDIA = "com.pimpo.pimpo.MEDIA_ACTION"
        const val EXTRA_TITLE = "title"
        const val EXTRA_ARTIST = "artist"
        const val EXTRA_PLAYING = "playing"
        const val EXTRA_DURATION = "durationMs"
        const val EXTRA_ACTION = "action"
        const val EXTRA_SHARING = "sharing"
        const val CHANNEL_ID = "pimpo_keepalive_v2"
        const val NOTIFICATION_ID = 7100
        private const val REQ_OPEN = 7101
        private const val REQ_TOGGLE = 7102
        private const val REQ_CLOSE = 7103
        private const val REQ_PREV = 7104
        private const val REQ_NEXT = 7105
    }

    private var mediaTitle: String = ""
    private var mediaArtist: String = ""
    private var mediaPlaying: Boolean = false
    private var mediaDurationMs: Long = 0L
    private var hasMedia: Boolean = false
    private var screenSharing: Boolean = false
    private var mediaProjectionActive: Boolean = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                hasMedia = false
                mediaPlaying = false
                screenSharing = false
                mediaProjectionActive = false
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_SCREEN_SHARE -> {
                screenSharing = intent.getBooleanExtra(EXTRA_SHARING, false)
                startForegroundCompat()
            }
            ACTION_START_PROJECTION -> {
                mediaProjectionActive = true
                startForegroundCompat()
            }
            ACTION_STOP_PROJECTION -> {
                mediaProjectionActive = false
                startForegroundCompat()
            }
            ACTION_UPDATE_MEDIA -> {
                mediaTitle = intent.getStringExtra(EXTRA_TITLE)?.trim().orEmpty()
                mediaArtist = intent.getStringExtra(EXTRA_ARTIST)?.trim().orEmpty()
                mediaPlaying = intent.getBooleanExtra(EXTRA_PLAYING, false)
                mediaDurationMs = intent.getLongExtra(EXTRA_DURATION, 0L)
                hasMedia = mediaTitle.isNotEmpty()
                startForegroundCompat()
            }
            else -> {
                startForegroundCompat()
            }
        }
        return START_STICKY
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Pimpo Keep Alive",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Keeps Pimpo connected for messages, waves, calls and music playback."
            setShowBadge(false)
            enableLights(false)
            enableVibration(false)
            setSound(null, null)
        }
        manager.createNotificationChannel(channel)
    }

    private fun locationGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val fine = ContextCompat.checkSelfPermission(
            this,
            android.Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            android.Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    private fun foregroundTypes(): Int {
        val media = hasMedia && mediaPlaying
        val projection = mediaProjectionActive && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        if (Build.VERSION.SDK_INT >= 34) {
            var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING
            if (media) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            if (locationGranted()) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            if (projection) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            return type
        }
        var type = 0
        if (media) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        if (locationGranted()) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        if (projection) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
        return type
    }

    private fun startForegroundCompat() {
        val notification = buildNotification()
        val type = foregroundTypes()
        try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, type)
            return
        } catch (_: Exception) {
            // Retry without LOCATION/PROJECTION if the OS rejects the start type.
        }
        try {
            var fallback = if (Build.VERSION.SDK_INT >= 34) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING
            } else {
                0
            }
            if (hasMedia && mediaPlaying) {
                fallback = fallback or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            }
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, fallback)
        } catch (_: Exception) {
            // Last resort: keep-alive only (still never dataSync).
            try {
                val minimal = if (Build.VERSION.SDK_INT >= 34) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING
                } else {
                    0
                }
                ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, minimal)
            } catch (_: Exception) {
            }
        }
    }

    private fun stopForegroundCompat() {
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
        }
    }

    private fun mediaActionPendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(ACTION_MEDIA).apply {
            setPackage(packageName)
            putExtra(EXTRA_ACTION, action)
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        return PendingIntent.getBroadcast(this, requestCode, intent, flags)
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        var openFlags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            openFlags = openFlags or PendingIntent.FLAG_IMMUTABLE
        }
        val contentIntent = PendingIntent.getActivity(this, REQ_OPEN, openIntent, openFlags)
        val builder: Notification.Builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentIntent(contentIntent)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setPriority(Notification.PRIORITY_LOW)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (hasMedia) {
            val title = mediaTitle.ifEmpty { "Pimpo" }
            val artist = mediaArtist.ifEmpty { "Now playing" }
            builder
                .setContentTitle(title)
                .setContentText(artist)
                .setOngoing(mediaPlaying)
                .setCategory(Notification.CATEGORY_TRANSPORT)
            val toggleIcon = if (mediaPlaying) {
                android.R.drawable.ic_media_pause
            } else {
                android.R.drawable.ic_media_play
            }
            val toggleLabel = if (mediaPlaying) "Pause" else "Play"
            val prevAction = Notification.Action.Builder(
                android.graphics.drawable.Icon.createWithResource(
                    this,
                    android.R.drawable.ic_media_previous
                ),
                "Prev",
                mediaActionPendingIntent("prev", REQ_PREV)
            ).build()
            val toggleAction = Notification.Action.Builder(
                android.graphics.drawable.Icon.createWithResource(this, toggleIcon),
                toggleLabel,
                mediaActionPendingIntent("toggle", REQ_TOGGLE)
            ).build()
            val nextAction = Notification.Action.Builder(
                android.graphics.drawable.Icon.createWithResource(
                    this,
                    android.R.drawable.ic_media_next
                ),
                "Next",
                mediaActionPendingIntent("next", REQ_NEXT)
            ).build()
            val closeAction = Notification.Action.Builder(
                android.graphics.drawable.Icon.createWithResource(
                    this,
                    android.R.drawable.ic_menu_close_clear_cancel
                ),
                "Close",
                mediaActionPendingIntent("close", REQ_CLOSE)
            ).build()
            builder.addAction(prevAction)
            builder.addAction(toggleAction)
            builder.addAction(nextAction)
            builder.addAction(closeAction)
            try {
                builder.setStyle(
                    Notification.MediaStyle()
                        .setShowActionsInCompactView(0, 1, 2)
                )
            } catch (_: Exception) {
            }
        } else {
            builder
                .setContentTitle("Pimpo is keeping you connected")
                .setContentText("Messages, waves, calls and Radar stay live in the background.")
                .setOngoing(true)
                .setCategory(Notification.CATEGORY_SERVICE)
        }
        return builder.build()
    }

    override fun onDestroy() {
        stopForegroundCompat()
        super.onDestroy()
    }
}
