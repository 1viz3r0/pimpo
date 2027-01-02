package com.pimpo.pimpo

import android.annotation.SuppressLint
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.DialogInterface
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.graphics.Color
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.View
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_PICK_MP3 = 4711
        private const val REQUEST_MEDIA_PROJECTION = 4712
        private const val REQUEST_BIOMETRIC = 4713
    }

    private var pendingMp3Result: MethodChannel.Result? = null
    private var keepAliveChannel: MethodChannel? = null
    private var nativeChannel: MethodChannel? = null
    private var mediaReceiver: BroadcastReceiver? = null
    private var shakeChannel: MethodChannel? = null
    private var shakeSensorManager: SensorManager? = null
    private var shakeSensor: Sensor? = null
    private var shakeListener: SensorEventListener? = null
    private var shakeActive: Boolean = false
    private var shakeRegistered: Boolean = false
    private var lastShakeAt: Long = 0L
    private var biometricInFlight: Boolean = false
    private var pendingBiometricResult: MethodChannel.Result? = null
    private var pendingMediaProjectionResult: MethodChannel.Result? = null
    private var mediaProjection: MediaProjection? = null
    private var mediaProjectionCallback: MediaProjection.Callback? = null
    private var mediaProjectionServiceActive: Boolean = false
    private var mediaProjectionStopHandled: Boolean = false
    private var embedView: EmbedWebView? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        registerMediaReceiver()
    }

    override fun onPause() {
        unregisterShakeSensor()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (shakeActive) registerShakeSensor()
    }

    override fun onDestroy() {
        val biometricResult = pendingBiometricResult
        pendingBiometricResult = null
        if (biometricResult != null) {
            try {
                biometricResult.success(false)
            } catch (_: Exception) {
            }
        }
        biometricInFlight = false
        pendingMediaProjectionResult = null
        mediaProjectionStopHandled = true
        clearMediaProjectionCallback()
        stopProjectionServiceInternal()
        try {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } catch (_: Exception) {
        }
        stopShakeListener()
        val receiver = mediaReceiver
        mediaReceiver = null
        if (receiver != null) {
            try {
                unregisterReceiver(receiver)
            } catch (_: Exception) {
            }
        }
        keepAliveChannel = null
        nativeChannel = null
        shakeChannel = null
        embedView = null
        try {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private fun startShakeListener(): Boolean {
        if (shakeListener != null) {
            shakeActive = true
            registerShakeSensor()
            return true
        }
        val manager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return false
        val sensor = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return false
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent?) {
                val values = event?.values ?: return
                if (values.size < 3) return
                val gx = values[0] / SensorManager.GRAVITY_EARTH
                val gy = values[1] / SensorManager.GRAVITY_EARTH
                val gz = values[2] / SensorManager.GRAVITY_EARTH
                val gForce = kotlin.math.sqrt((gx * gx + gy * gy + gz * gz).toDouble()).toFloat()
                if (gForce > 2.3f) {
                    val now = SystemClock.elapsedRealtime()
                    if (now - lastShakeAt > 1600L) {
                        lastShakeAt = now
                        runOnUiThread {
                            try {
                                shakeChannel?.invokeMethod("onDeviceShake", null)
                            } catch (_: Exception) {
                            }
                        }
                    }
                }
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
            }
        }
        shakeSensorManager = manager
        shakeSensor = sensor
        shakeListener = listener
        shakeActive = true
        if (!registerShakeSensor()) {
            shakeActive = false
            shakeListener = null
            shakeSensor = null
            shakeSensorManager = null
            return false
        }
        return true
    }

    private fun registerShakeSensor(): Boolean {
        if (shakeRegistered) return true
        val manager = shakeSensorManager ?: return false
        val sensor = shakeSensor ?: return false
        val listener = shakeListener ?: return false
        return try {
            manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
            shakeRegistered = true
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun unregisterShakeSensor() {
        if (!shakeRegistered) return
        shakeRegistered = false
        val listener = shakeListener ?: return
        val manager = shakeSensorManager ?: return
        try {
            manager.unregisterListener(listener)
        } catch (_: Exception) {
        }
    }

    private fun stopShakeListener() {
        shakeActive = false
        unregisterShakeSensor()
        shakeListener = null
        shakeSensor = null
        shakeSensorManager = null
    }

    private fun authenticateBiometric(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            authenticateWithKeyguard(result)
            return
        }
        if (biometricInFlight) {
            result.success(false)
            return
        }
        biometricInFlight = true
        var settled = false
        fun finish(ok: Boolean) {
            if (settled) return
            settled = true
            biometricInFlight = false
            try {
                result.success(ok)
            } catch (_: Exception) {
            }
        }
        try {
            val executor = mainExecutor
            val builder = BiometricPrompt.Builder(this)
                .setTitle("Unlock Pimpo")
                .setSubtitle("Confirm it's you to continue")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
            } else {
                builder.setNegativeButton(
                    "Use PIN",
                    executor,
                    DialogInterface.OnClickListener { _, _ -> finish(false) }
                )
            }
            val prompt = builder.build()
            prompt.authenticate(
                CancellationSignal(),
                executor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        authResult: BiometricPrompt.AuthenticationResult?
                    ) {
                        finish(true)
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                        finish(false)
                    }

                    override fun onAuthenticationFailed() {
                    }
                }
            )
        } catch (_: Throwable) {
            finish(false)
        }
    }

    private fun authenticateWithKeyguard(result: MethodChannel.Result) {
        try {
            if (pendingBiometricResult != null) {
                result.success(false)
                return
            }
            val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            if (keyguard == null || !keyguard.isDeviceSecure) {
                result.success(false)
                return
            }
            val intent = keyguard.createConfirmDeviceCredentialIntent(
                "Unlock Pimpo",
                "Confirm it's you to continue"
            )
            if (intent == null) {
                result.success(false)
                return
            }
            pendingBiometricResult = result
            startActivityForResult(intent, REQUEST_BIOMETRIC)
        } catch (_: Throwable) {
            pendingBiometricResult = null
            try {
                result.success(false)
            } catch (_: Exception) {
            }
        }
    }

    private fun registerMediaReceiver() {
        if (mediaReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val action = intent?.getStringExtra(PimpoKeepAliveService.EXTRA_ACTION)?.trim().orEmpty()
                if (action.isEmpty()) return
                try {
                    keepAliveChannel?.invokeMethod("onMediaAction", mapOf("action" to action))
                } catch (_: Exception) {
                }
            }
        }
        mediaReceiver = receiver
        val filter = IntentFilter(PimpoKeepAliveService.ACTION_MEDIA)
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                registerReceiver(receiver, filter)
            }
        } catch (_: Exception) {
        }
    }

    private fun maybeStartKeepAlive() {
        if (Build.VERSION.SDK_INT >= 33) {
            val granted = checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (!granted) return
        }
        val intent = Intent(this, PimpoKeepAliveService::class.java).apply {
            action = PimpoKeepAliveService.ACTION_START
        }
        startKeepAliveIntent(intent)
    }

    private fun startKeepAliveIntent(intent: Intent) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
        } catch (_: Exception) {
        }
    }

    private fun setSecureScreen(enabled: Boolean) {
        try {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        } catch (_: Exception) {
        }
    }

    private fun fieldIn(clazz: Class<*>, name: String): java.lang.reflect.Field? {
        var current: Class<*>? = clazz
        while (current != null) {
            try {
                val field = current.getDeclaredField(name)
                field.isAccessible = true
                return field
            } catch (_: Exception) {
            }
            current = current.superclass
        }
        return null
    }

    private fun getUserMediaImpl(): Any? {
        return try {
            val pluginClass = Class.forName("com.cloudwebrtc.webrtc.FlutterWebRTCPlugin")
            val plugin = fieldIn(pluginClass, "sharedSingleton")?.get(null) ?: return null
            val handler = fieldIn(plugin.javaClass, "methodCallHandler")?.get(plugin) ?: return null
            fieldIn(handler.javaClass, "getUserMediaImpl")?.get(handler)
        } catch (_: Throwable) {
            null
        }
    }

    private fun injectMediaProjectionConsent(data: Intent): Boolean {
        return try {
            val impl = getUserMediaImpl() ?: return false
            val field = fieldIn(impl.javaClass, "mediaProjectionData") ?: return false
            field.set(impl, data)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun clearMediaProjectionCallback() {
        val projection = mediaProjection
        val callback = mediaProjectionCallback
        mediaProjection = null
        mediaProjectionCallback = null
        if (projection != null && callback != null) {
            try {
                projection.unregisterCallback(callback)
            } catch (_: Exception) {
            }
        }
    }

    private fun stopProjectionServiceInternal() {
        if (mediaProjectionServiceActive) {
            try {
                val intent = Intent(this, PimpoKeepAliveService::class.java).apply {
                    action = PimpoKeepAliveService.ACTION_STOP_PROJECTION
                }
                startKeepAliveIntent(intent)
            } catch (_: Exception) {
            }
        }
        mediaProjectionServiceActive = false
    }

    private fun handleMediaProjectionStopped() {
        if (mediaProjectionStopHandled) return
        mediaProjectionStopHandled = true
        clearMediaProjectionCallback()
        stopProjectionServiceInternal()
        try {
            nativeChannel?.invokeMethod("onMediaProjectionStopped", null)
        } catch (_: Exception) {
        }
    }

    private fun bindMediaProjectionCallback(trackId: String): Boolean {
        if (trackId.isBlank()) return false
        return try {
            val impl = getUserMediaImpl() ?: return false
            val info = try {
                impl.javaClass.getMethod("getCapturerInfo", String::class.java).invoke(impl, trackId)
            } catch (_: Throwable) {
                return false
            } ?: return false
            val capturer = fieldIn(info.javaClass, "capturer")?.get(info) ?: return false
            val projection = fieldIn(capturer.javaClass, "mediaProjection")?.get(capturer) as? MediaProjection
                ?: return false
            clearMediaProjectionCallback()
            mediaProjection = projection
            mediaProjectionStopHandled = false
            val callback = object : MediaProjection.Callback() {
                override fun onStop() {
                    super.onStop()
                    handleMediaProjectionStopped()
                }
            }
            mediaProjectionCallback = callback
            projection.registerCallback(callback, Handler(Looper.getMainLooper()))
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun startMediaProjectionService(result: MethodChannel.Result) {
        if (pendingMediaProjectionResult != null) {
            result.success(false)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) {
            result.success(false)
            return
        }
        try {
            val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
            if (manager == null) {
                result.success(false)
                return
            }
            pendingMediaProjectionResult = result
            startActivityForResult(manager.createScreenCaptureIntent(), REQUEST_MEDIA_PROJECTION)
        } catch (error: Exception) {
            pendingMediaProjectionResult = null
            try {
                result.error("PROJECTION_FAILED", error.message, null)
            } catch (_: Exception) {
            }
        }
    }

    private fun stopMediaProjectionService() {
        mediaProjectionStopHandled = true
        clearMediaProjectionCallback()
        stopProjectionServiceInternal()
    }

    private fun handleMediaProjectionResult(resultCode: Int, data: Intent?) {
        val result = pendingMediaProjectionResult ?: return
        pendingMediaProjectionResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            try {
                result.success(false)
            } catch (_: Exception) {
            }
            return
        }
        if (!injectMediaProjectionConsent(data)) {
            try {
                result.success(false)
            } catch (_: Exception) {
            }
            return
        }
        try {
            val intent = Intent(this, PimpoKeepAliveService::class.java).apply {
                action = PimpoKeepAliveService.ACTION_START_PROJECTION
            }
            startKeepAliveIntent(intent)
            mediaProjectionServiceActive = true
            mediaProjectionStopHandled = false
            result.success(true)
        } catch (error: Exception) {
            mediaProjectionServiceActive = false
            try {
                result.error("PROJECTION_START_FAILED", error.message, null)
            } catch (_: Exception) {
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val embedChannel = MethodChannel(messenger, "pimpo/embed_ctrl")
        embedChannel.setMethodCallHandler { call, result ->
            val view = embedView
            try {
                when (call.method) {
                    "loadVideo" -> {
                        val videoId = call.argument<String>("videoId") ?: ""
                        view?.loadVideo(videoId)
                        result.success(true)
                    }
                    "play" -> {
                        view?.play()
                        result.success(true)
                    }
                    "pause" -> {
                        view?.pause()
                        result.success(true)
                    }
                    "seekTo" -> {
                        val seconds = call.argument<Number>("seconds")?.toDouble() ?: 0.0
                        view?.seekTo(seconds)
                        result.success(true)
                    }
                    "skipBy" -> {
                        val delta = call.argument<Number>("delta")?.toDouble() ?: 0.0
                        view?.skipBy(delta)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("EMBED_FAILED", error.message, null)
            }
        }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "pimpo/embed_player",
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                    val created = EmbedWebView(context, embedChannel)
                    embedView = created
                    return created
                }
            }
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pimpo/open_url")
            .setMethodCallHandler { call, result ->
                if (call.method != "openUrl") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("INVALID_URL", "Missing URL", null)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                    result.success(true)
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.pimpo.app/media_saver")
            .setMethodCallHandler { call, result ->
                if (call.method != "saveToGallery") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val fileName = call.argument<String>("fileName")
                val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                if (bytes == null || bytes.isEmpty() || fileName.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing image bytes or file name", null)
                    return@setMethodCallHandler
                }
                try {
                    val safeName = fileName.replace(Regex("[^A-Za-z0-9._-]"), "_")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val resolver = contentResolver
                        val values = ContentValues().apply {
                            put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
                            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Pimpo")
                            put(MediaStore.Images.Media.IS_PENDING, 1)
                        }
                        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                        if (uri == null) {
                            result.error("SAVE_FAILED", "Could not create gallery entry", null)
                            return@setMethodCallHandler
                        }
                        resolver.openOutputStream(uri)?.use { out -> out.write(bytes) }
                        values.clear()
                        values.put(MediaStore.Images.Media.IS_PENDING, 0)
                        resolver.update(uri, values, null, null)
                        result.success(true)
                    } else {
                        @Suppress("DEPRECATION")
                        val dir = File(
                            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                            "Pimpo"
                        )
                        if (!dir.exists()) dir.mkdirs()
                        val file = File(dir, safeName)
                        FileOutputStream(file).use { out -> out.write(bytes) }
                        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                        if (bitmap != null) {
                            MediaStore.Images.Media.insertImage(contentResolver, bitmap, safeName, "Pimpo")
                            bitmap.recycle()
                        }
                        result.success(true)
                    }
                } catch (error: Exception) {
                    result.error("SAVE_FAILED", error.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.pimpo.app/mp3_picker")
            .setMethodCallHandler { call, result ->
                if (call.method != "pickMp3") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pendingMp3Result != null) {
                    result.error("BUSY", "MP3 picker is already open", null)
                    return@setMethodCallHandler
                }
                pendingMp3Result = result
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "audio/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "audio/mpeg", "audio/mp3", "audio/mp4", "audio/m4a", "audio/wav", "audio/x-wav"))
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
                    }
                    startActivityForResult(intent, REQUEST_PICK_MP3)
                } catch (error: Exception) {
                    pendingMp3Result = null
                    result.error("PICKER_FAILED", error.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.pimpo.app/apk_installer")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getInstalledVersion" -> {
                            val version = try {
                                packageManager.getPackageInfo(packageName, 0).versionName ?: "0.0.0"
                            } catch (_: Exception) {
                                "0.0.0"
                            }
                            result.success(version)
                        }
                        "getPrimaryAbi" -> {
                            val abi = Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"
                            result.success(abi)
                        }
                        "canInstallPackages" -> {
                            val can = if (Build.VERSION.SDK_INT >= 26) {
                                packageManager.canRequestPackageInstalls()
                            } else {
                                true
                            }
                            result.success(can)
                        }
                        "openInstallSettings" -> {
                            try {
                                val intent = if (Build.VERSION.SDK_INT >= 26) {
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName")
                                    ).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                } else {
                                    Intent(Settings.ACTION_SECURITY_SETTINGS).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (error: Exception) {
                                result.error(
                                    "SETTINGS_FAILED",
                                    error.message ?: "Could not open install settings",
                                    null
                                )
                            }
                        }
                        "installApk" -> {
                            val path = call.argument<String>("path")?.trim().orEmpty()
                            if (path.isEmpty()) {
                                result.error("INVALID_PATH", "Missing APK path", null)
                                return@setMethodCallHandler
                            }
                            val file = File(path)
                            if (!file.exists()) {
                                result.error("FILE_MISSING", "Downloaded APK was not found", null)
                                return@setMethodCallHandler
                            }
                            try {
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileprovider",
                                    file
                                )
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "application/vnd.android.package-archive")
                                    addFlags(
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                            Intent.FLAG_ACTIVITY_NEW_TASK
                                    )
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (error: Exception) {
                                result.error(
                                    "INSTALL_FAILED",
                                    error.message ?: "Could not open APK installer",
                                    null
                                )
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    try {
                        result.error(
                            "INSTALLER_ERROR",
                            error.message ?: "Installer error",
                            null
                        )
                    } catch (_: Exception) {
                    }
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.pimpo.app/device_music")
            .setMethodCallHandler { call, result ->
                if (call.method != "scanDeviceAudio") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val tracks = ArrayList<Map<String, Any>>()
                    val projection = arrayOf(
                        MediaStore.Audio.Media._ID,
                        MediaStore.Audio.Media.TITLE,
                        MediaStore.Audio.Media.ARTIST,
                        MediaStore.Audio.Media.DATA,
                        MediaStore.Audio.Media.DURATION
                    )
                    val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
                    val sortOrder = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"
                    contentResolver.query(
                        MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                        projection,
                        selection,
                        null,
                        sortOrder
                    )?.use { cursor ->
                        val idIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                        val titleIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                        val artistIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                        val dataIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
                        val durationIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                        while (cursor.moveToNext() && tracks.size < 1500) {
                            val path = cursor.getString(dataIdx) ?: continue
                            val lower = path.lowercase()
                            if (!(lower.endsWith(".mp3") || lower.endsWith(".m4a") ||
                                        lower.endsWith(".flac") || lower.endsWith(".wav"))) {
                                continue
                            }
                            val title = (cursor.getString(titleIdx) ?: "").trim().ifEmpty {
                                File(path).nameWithoutExtension
                            }
                            val artist = (cursor.getString(artistIdx) ?: "").trim().ifEmpty { "My Phone" }
                            val duration = cursor.getLong(durationIdx).coerceAtLeast(0L)
                            tracks.add(
                                mapOf(
                                    "id" to cursor.getLong(idIdx).toString(),
                                    "title" to title,
                                    "artist" to artist,
                                    "path" to path,
                                    "durationMs" to duration
                                )
                            )
                        }
                    }
                    result.success(tracks)
                } catch (_: SecurityException) {
                    result.success(emptyList<Map<String, Any>>())
                } catch (_: Exception) {
                    result.success(emptyList<Map<String, Any>>())
                }
            }

        keepAliveChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.pimpo.app/keepalive")
        keepAliveChannel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        maybeStartKeepAlive()
                        result.success(true)
                    }
                    "updateMedia" -> {
                        val args = call.arguments as? Map<*, *>
                        val intent = Intent(this, PimpoKeepAliveService::class.java).apply {
                            action = PimpoKeepAliveService.ACTION_UPDATE_MEDIA
                            putExtra(PimpoKeepAliveService.EXTRA_TITLE, (args?.get("title") ?: "").toString())
                            putExtra(PimpoKeepAliveService.EXTRA_ARTIST, (args?.get("artist") ?: "").toString())
                            putExtra(PimpoKeepAliveService.EXTRA_PLAYING, args?.get("playing") == true)
                            putExtra(
                                PimpoKeepAliveService.EXTRA_DURATION,
                                (args?.get("durationMs") as? Number)?.toLong() ?: 0L
                            )
                        }
                        startKeepAliveIntent(intent)
                        result.success(true)
                    }
                    "stop" -> {
                        try {
                            stopService(Intent(this, PimpoKeepAliveService::class.java))
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                try {
                    result.success(false)
                } catch (_: Exception) {
                }
            }
        }

        val native = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pimpo/native")
        nativeChannel = native
        shakeChannel = native
        native.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "authenticateBiometric" -> authenticateBiometric(result)
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    }
                    "startShakeListener" -> result.success(startShakeListener())
                    "stopShakeListener" -> {
                        stopShakeListener()
                        result.success(true)
                    }
                    "updateHomeWidget" -> {
                        val title = call.argument<String>("title") ?: "Pimpo"
                        val subtitle = call.argument<String>("subtitle") ?: "Tap to open Pimpo"
                        val status = call.argument<String>("status") ?: ""
                        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                        prefs.edit()
                            .putString("flutter.pimpo_w_title", title)
                            .putString("flutter.pimpo_w_sub", subtitle)
                            .putString("flutter.pimpo_w_status", status)
                            .apply()
                        try {
                            sendBroadcast(
                                Intent(PimpoWidgetProvider.ACTION_WIDGET_UPDATE).setPackage(packageName)
                            )
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "setScreenSharing" -> {
                        val sharing = call.argument<Boolean>("sharing") ?: false
                        try {
                            val intent = Intent(this, PimpoKeepAliveService::class.java).apply {
                                action = PimpoKeepAliveService.ACTION_SCREEN_SHARE
                                putExtra(PimpoKeepAliveService.EXTRA_SHARING, sharing)
                            }
                            startKeepAliveIntent(intent)
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "setSecureScreen" -> {
                        val enabled = call.argument<Boolean>("enabled")
                            ?: call.argument<Boolean>("secure")
                            ?: false
                        runOnUiThread {
                            setSecureScreen(enabled)
                            result.success(true)
                        }
                    }
                    "saveAudioToDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath") ?: ""
                        val rawName = call.argument<String>("fileName") ?: "track.mp3"
                        val title = call.argument<String>("title") ?: ""
                        val artist = call.argument<String>("artist") ?: ""
                        val cleaned = rawName.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim().ifBlank {
                            "track_${System.currentTimeMillis()}.mp3"
                        }
                        val fileName = if (cleaned.lowercase().endsWith(".mp3")) cleaned else "$cleaned.mp3"
                        val saved = saveAudioToDownloads(sourcePath, fileName, title, artist)
                        if (saved != null) {
                            result.success(saved)
                        } else {
                            result.error("SAVE_FAILED", "Could not save audio to Music/Pimpo", null)
                        }
                    }
                    "startMediaProjectionService" -> startMediaProjectionService(result)
                    "stopMediaProjectionService" -> {
                        runOnUiThread {
                            stopMediaProjectionService()
                            result.success(true)
                        }
                    }
                    "bindMediaProjectionCallback" -> {
                        val trackId = call.argument<String>("trackId")
                            ?: call.argument<String>("track_id")
                            ?: ""
                        result.success(bindMediaProjectionCallback(trackId))
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                try {
                    result.success(false)
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun saveAudioToDownloads(
        sourcePath: String,
        fileName: String,
        title: String,
        artist: String
    ): String? {
        return try {
            val source = File(sourcePath)
            if (!source.exists() || source.length() <= 0L) return null
            val displayDir = "Music/Pimpo"
            if (Build.VERSION.SDK_INT >= 29) {
                val resolver = contentResolver
                val values = ContentValues().apply {
                    put(MediaStore.Audio.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Audio.Media.MIME_TYPE, "audio/mpeg")
                    put(MediaStore.Audio.Media.TITLE, title.ifBlank { fileName.substringBeforeLast('.') })
                    put(MediaStore.Audio.Media.ARTIST, artist.ifBlank { "Unknown artist" })
                    put(
                        MediaStore.Audio.Media.RELATIVE_PATH,
                        Environment.DIRECTORY_MUSIC + "/Pimpo"
                    )
                    put(MediaStore.Audio.Media.IS_PENDING, 1)
                }
                val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return null
                try {
                    resolver.openOutputStream(uri)?.use { output ->
                        source.inputStream().use { input -> input.copyTo(output) }
                        output.flush()
                    } ?: throw IllegalStateException("No output stream")
                    val done = ContentValues().apply {
                        put(MediaStore.Audio.Media.IS_PENDING, 0)
                    }
                    resolver.update(uri, done, null, null)
                    "$displayDir/$fileName"
                } catch (error: Exception) {
                    try {
                        resolver.delete(uri, null, null)
                    } catch (_: Exception) {
                    }
                    null
                }
            } else {
                @Suppress("DEPRECATION")
                val dir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC),
                    "Pimpo"
                )
                if (!dir.exists()) dir.mkdirs()
                val target = File(dir, fileName)
                source.inputStream().use { input ->
                    FileOutputStream(target).use { output -> input.copyTo(output) }
                }
                "$displayDir/$fileName"
            }
        } catch (_: Exception) {
            null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_BIOMETRIC) {
            val result = pendingBiometricResult
            pendingBiometricResult = null
            try {
                result?.success(resultCode == Activity.RESULT_OK)
            } catch (_: Exception) {
            }
            return
        }
        if (requestCode == REQUEST_MEDIA_PROJECTION) {
            handleMediaProjectionResult(resultCode, data)
            return
        }
        if (requestCode != REQUEST_PICK_MP3) return
        val result = pendingMp3Result
        pendingMp3Result = null
        if (result == null) return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val name = queryDisplayName(uri) ?: "track.mp3"
            val safeName = name.replace(Regex("[^A-Za-z0-9._-]"), "_").ifBlank { "track.mp3" }
            val dir = File(cacheDir, "mp3_picker")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, safeName)
            val input = contentResolver.openInputStream(uri)
                ?: throw IllegalStateException("Could not open selected audio file")
            input.use { source ->
                file.outputStream().use { target -> source.copyTo(target) }
            }
            if (file.length() <= 0L) {
                file.delete()
                throw IllegalStateException("Selected audio file is empty")
            }
            result.success(mapOf("path" to file.absolutePath, "name" to name))
        } catch (error: Exception) {
            result.error("COPY_FAILED", error.message, null)
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) {
                        val value = cursor.getString(index)
                        if (!value.isNullOrBlank()) return value
                    }
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment
    }
}


@SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
class EmbedWebView(context: Context, private val channel: MethodChannel?) : PlatformView {
    private val web: WebView = WebView(context)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var queuedVideo: String = ""
    private var wantPlaying: Boolean = false

    init {
        web.setBackgroundColor(Color.BLACK)
        web.settings.javaScriptEnabled = true
        web.settings.mediaPlaybackRequiresUserGesture = false
        web.settings.domStorageEnabled = true
        web.settings.loadWithOverviewMode = true
        web.settings.useWideViewPort = true
        web.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                if (queuedVideo.isNotEmpty()) {
                    eval("pimpoLoad('${safeId(queuedVideo)}');")
                    if (wantPlaying) eval("pimpoPlay();") else eval("pimpoPause();")
                }
            }
        }
        web.webChromeClient = WebChromeClient()
        web.addJavascriptInterface(Bridge(), "PimpoBridge")
        web.loadDataWithBaseURL(
            "https://www.youtube.com",
            EMBED_HTML,
            "text/html",
            "utf-8",
            null
        )
    }

    inner class Bridge {
        @JavascriptInterface
        fun onState(playing: Boolean, posSec: Double, durSec: Double) {
            mainHandler.post {
                channel?.invokeMethod(
                    "onState",
                    mapOf(
                        "playing" to playing,
                        "posSec" to posSec,
                        "durSec" to durSec
                    )
                )
            }
        }

        @JavascriptInterface
        fun onEnded() {
            mainHandler.post {
                channel?.invokeMethod("onEnded", null)
            }
        }
    }

    private fun eval(script: String) {
        mainHandler.post {
            try {
                web.evaluateJavascript(script, null)
            } catch (_: Exception) {
            }
        }
    }

    private fun safeId(value: String): String =
        value.replace(Regex("[^A-Za-z0-9_-]"), "")

    fun loadVideo(videoId: String) {
        queuedVideo = safeId(videoId)
        wantPlaying = true
        eval("pimpoLoad('${safeId(videoId)}');")
    }

    fun play() {
        wantPlaying = true
        eval("pimpoPlay();")
    }

    fun pause() {
        wantPlaying = false
        eval("pimpoPause();")
    }

    fun seekTo(seconds: Double) {
        eval("pimpoSeek(${seconds});")
    }

    fun skipBy(delta: Double) {
        eval("pimpoSkip(${delta});")
    }

    override fun getView(): View = web

    override fun dispose() {
        try {
            web.removeJavascriptInterface("PimpoBridge")
            web.loadUrl("about:blank")
            web.destroy()
        } catch (_: Exception) {
        }
    }

    companion object {
        private const val EMBED_HTML = """
<!DOCTYPE html>
<html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;padding:0;background:#000;overflow:hidden;height:100%;width:100%}#player{width:100%;height:100%}iframe{width:100%;height:100%;border:0}</style>
</head><body><div id="player"></div>
<script src="https://www.youtube.com/iframe_api"></script>
<script>
var player=null; var pendingVideo=''; var endedSent=false;
function tick(){ try{ if(player && player.getCurrentTime){ var st=player.getPlayerState(); var p=player.getCurrentTime()||0; var d=player.getDuration()||0; var playing=(st==1); if(playing){endedSent=false;} PimpoBridge.onState(playing, p, d); if(st==0 && pendingVideo && !endedSent){ endedSent=true; PimpoBridge.onEnded(); } } }catch(e){} }
setInterval(tick, 500);
function onYouTubeIframeAPIReady(){ player=new YT.Player('player',{width:'100%',height:'100%',videoId:pendingVideo,playerVars:{autoplay:1,controls:0,playsinline:1,rel:0,modestbranding:1,iv_load_policy:3,fs:0},events:{onReady:function(e){ if(pendingVideo){ e.target.loadVideoById(pendingVideo); } },onStateChange:function(e){ if(e.data==1){ endedSent=false; } if(e.data==0 && pendingVideo && !endedSent){ endedSent=true; PimpoBridge.onEnded(); } tick(); }}}); }
function pimpoLoad(id){ pendingVideo=id; endedSent=false; if(player && player.loadVideoById){ player.loadVideoById(id); } }
function pimpoPlay(){ if(player && player.playVideo){ player.playVideo(); } }
function pimpoPause(){ if(player && player.pauseVideo){ player.pauseVideo(); } }
function pimpoSeek(s){ if(player && player.seekTo){ player.seekTo(s, true); } }
function pimpoSkip(d){ if(player && player.getCurrentTime && player.seekTo){ player.seekTo((player.getCurrentTime()||0)+d, true); } }
</script></body></html>
"""
    }
}
