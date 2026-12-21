package app.sivakundalini.org

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.WallpaperManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import androidx.core.view.WindowCompat
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : AudioServiceFragmentActivity() {

    private val SECURITY_CHANNEL = "app.sivakundalini.org/security"
    private val RINGTONE_CHANNEL  = "app.sivakundalini.org/ringtone"
    private val WALLPAPER_CHANNEL = "app.sivakundalini.org/wallpaper"
    private var isSecureMode = false

    companion object {
        // Channel ID used by OneSignal for push notifications.
        // Must match:
        //   - AndroidManifest: com.onesignal.NotificationChannelId
        //   - Backend notificationService.js: android_channel_id
        // Versioned so Android recreates it with the new sound after an update.
        const val ONESIGNAL_CHANNEL_ID   = "sks_notifications_v2"
        const val ONESIGNAL_CHANNEL_NAME = "SKS Notifications"
        // Persisted user choice for the Sivoham app notification sound.
        // Absent => false (default OFF, system default sound).
        const val SOUND_PREFS = "sks_sound_prefs"
        const val KEY_APP_SOUND_ENABLED = "app_notification_sound_enabled"
    }

    // ── Lifecycle ──────────────────────────────────────────────────────────────

    override fun onCreate(savedInstanceState: Bundle?) {
        // Explicitly request edge-to-edge natively for consistency across
        // Android versions. Note: this alone does NOT stop the OS from
        // painting its translucent 3-button-nav contrast scrim — on
        // targetSdk 36, Window.navigationBarColor/isNavigationBarContrastEnforced
        // set here are unreliable because the embedding re-syncs window
        // insets/attributes from Flutter's *Dart-side* SystemUiOverlayStyle
        // on every resume/config change, which otherwise leaves this native
        // value in place but never actually disables the scrim that Android
        // draws once edge-to-edge is active. The actual fix is
        // `systemNavigationBarContrastEnforced: false` in the Dart
        // SystemUiOverlayStyle (see lib/main.dart) — that's the channel
        // Flutter's own embedding documents as the supported way to turn
        // this scrim off, and it is re-applied on every overlay-style sync.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        applyAppSoundChannel()
    }

    override fun onResume() {
        super.onResume()
        if (isSecureMode) enableSecureMode()
    }

    // ── OneSignal notification channel ────────────────────────────────────────

    private fun isAppSoundEnabled(): Boolean =
        getSharedPreferences(SOUND_PREFS, Context.MODE_PRIVATE)
            .getBoolean(KEY_APP_SOUND_ENABLED, false)

    private fun sivohamSoundUri(): Uri =
        Uri.parse("android.resource://$packageName/raw/sivoham_ringtone")

    private fun sivohamAudioAttributes(): AudioAttributes =
        AudioAttributes.Builder()
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .build()

    /**
     * Applies the user's "App Notification Sound" choice to the push channel.
     *
     * A channel's sound cannot be changed after creation, and re-creating a
     * deleted channel with the same id restores its previous settings
     * (including the old sound). So:
     *  - ON  : make sure the channel exists with the Sivoham sound.
     *  - OFF : delete the channel and do NOT recreate it, so pushes fall back
     *          to the OneSignal default channel with the system default sound.
     * This only ever touches this app's own channels.
     */
    private fun applyAppSoundChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.deleteNotificationChannel("sks_notifications")    // v1
        if (!isAppSoundEnabled()) {
            nm.deleteNotificationChannel(ONESIGNAL_CHANNEL_ID)
            return
        }
        if (nm.getNotificationChannel(ONESIGNAL_CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            ONESIGNAL_CHANNEL_ID,
            ONESIGNAL_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "SKS spiritual updates and course notifications"
            setSound(sivohamSoundUri(), sivohamAudioAttributes())
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 250, 250, 250)
            enableLights(true)
            lightColor = 0xFFFF6F00.toInt() // saffron orange
        }
        nm.createNotificationChannel(channel)
        println("✅ SKS notification channel created with Sivoham ringtone")
    }
    // ── Flutter engine / method channels ──────────────────────────────────────

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        setupSecurityChannel(flutterEngine)
        setupRingtoneChannel(flutterEngine)
        setupWallpaperChannel(flutterEngine)
    }

    private fun setupSecurityChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enableSecureMode"    -> { enableSecureMode();  result.success(true) }
                    "disableSecureMode"   -> { disableSecureMode(); result.success(true) }
                    "checkScreenRecording" -> result.success(isSecureMode)
                    else                  -> result.notImplemented()
                }
            }
    }

    private fun setupRingtoneChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RINGTONE_CHANNEL)
            .setMethodCallHandler { call, result ->
                val path  = call.argument<String>("path")
                val title = call.argument<String>("title") ?: "Sivoham"
                when (call.method) {
                    "setRingtone" -> {
                        if (path == null) { result.error("INVALID_ARGUMENT", "path required", null); return@setMethodCallHandler }
                        result.success(setSystemSound(path, title, RingtoneManager.TYPE_RINGTONE))
                    }
                    "setAlarm" -> {
                        if (path == null) { result.error("INVALID_ARGUMENT", "path required", null); return@setMethodCallHandler }
                        result.success(setSystemSound(path, title, RingtoneManager.TYPE_ALARM))
                    }
                    "setAppNotification" -> {
                        if (path == null) { result.error("INVALID_ARGUMENT", "path required", null); return@setMethodCallHandler }
                        result.success(setAppNotificationSound(path, title))
                    }
                    // ── Check if Sivoham is currently set ──────────────────────
                    "checkRingtone"      -> result.success(isSivohamSet(RingtoneManager.TYPE_RINGTONE))
                    "checkAlarm"         -> result.success(isSivohamSet(RingtoneManager.TYPE_ALARM))
                    "checkAppNotification" -> result.success(isSivohamAppNotificationSet())
                    // ── Reset to system default ────────────────────────────────
                    "resetRingtone"      -> result.success(resetSystemSound(RingtoneManager.TYPE_RINGTONE))
                    "resetAlarm"         -> result.success(resetSystemSound(RingtoneManager.TYPE_ALARM))
                    "resetAppNotification" -> result.success(resetAppNotificationSound())
                    "openSettings"   -> { openSystemSettings(); result.success(true) }
                    "checkPermission" -> {
                        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                            Settings.System.canWrite(this) else true
                        result.success(ok)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun setupWallpaperChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WALLPAPER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setWallpaper" -> {
                        val path = call.argument<String>("path")
                        if (path == null) { result.error("INVALID_ARGUMENT", "path required", null); return@setMethodCallHandler }
                        // target: "home" | "lock" | "both". Defaults to "home" so callers
                        // that don't pass a target (e.g. auto-rotation) keep the lock
                        // screen untouched.
                        val target = call.argument<String>("target") ?: "home"
                        result.success(setWallpaper(path, target))
                    }
                    "scheduleWallpaperAlarm" -> {
                        // intervalMs param kept for API compat but ignored —
                        // the interval is fixed at 15 min inside the receiver.
                        WallpaperRotationReceiver.schedule(this)
                        result.success(true)
                    }
                    "cancelWallpaperAlarm" -> {
                        WallpaperRotationReceiver.cancel(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // ── Ringtone / system sound ────────────────────────────────────────────────

    /**
     * Sets a system sound (ringtone / notification / alarm) using the modern
     * MediaStore API that works on Android 10+ (API 29+).
     *
     * Enhanced version with better compatibility across all Android devices.
     */
    private fun setSystemSound(filePath: String, title: String, type: Int): Boolean {
        return try {
            // 1. Check WRITE_SETTINGS permission (required for ringtone/notification/alarm)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.System.canWrite(this)) {
                val intent = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS)
                    .setData(Uri.parse("package:$packageName"))
                startActivity(intent)
                return false
            }

            val sourceFile = File(filePath)
            if (!sourceFile.exists()) {
                println("❌ Sound file not found: $filePath")
                return false
            }

            val isRingtone     = type == RingtoneManager.TYPE_RINGTONE
            val isNotification = type == RingtoneManager.TYPE_NOTIFICATION
            val isAlarm        = type == RingtoneManager.TYPE_ALARM

            // Determine the correct folder for this sound type
            val relativePath = when {
                isAlarm        -> "Alarms/"
                isNotification -> "Notifications/"
                else           -> "Ringtones/"
            }

            val soundUri: Uri

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                // Android 10+: use MediaStore without DATA column
                val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)

                // Delete existing entries with the same title to avoid duplicates
                contentResolver.delete(
                    collection,
                    "${MediaStore.MediaColumns.TITLE} = ?",
                    arrayOf(title)
                )

                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, "$title.mp3")
                    put(MediaStore.MediaColumns.TITLE, title)
                    put(MediaStore.MediaColumns.MIME_TYPE, "audio/mpeg")
                    put(MediaStore.Audio.Media.IS_RINGTONE,     if (isRingtone)     1 else 0)
                    put(MediaStore.Audio.Media.IS_NOTIFICATION, if (isNotification) 1 else 0)
                    put(MediaStore.Audio.Media.IS_ALARM,        if (isAlarm)        1 else 0)
                    put(MediaStore.Audio.Media.IS_MUSIC, 0)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                }

                val newUri = contentResolver.insert(collection, values)
                    ?: run { println("❌ MediaStore insert failed"); return false }

                // Write audio bytes
                contentResolver.openOutputStream(newUri)?.use { out ->
                    FileInputStream(sourceFile).use { it.copyTo(out) }
                }

                soundUri = newUri
            } else {
                // Android 9 and below: legacy approach
                // Copy file to the appropriate public directory
                val publicDir = when {
                    isAlarm        -> android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_ALARMS)
                    isNotification -> android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_NOTIFICATIONS)
                    else           -> android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_RINGTONES)
                }
                
                if (!publicDir.exists()) {
                    publicDir.mkdirs()
                }
                
                val destFile = File(publicDir, "$title.mp3")
                sourceFile.copyTo(destFile, overwrite = true)
                
                @Suppress("DEPRECATION")
                val collection = MediaStore.Audio.Media.getContentUriForPath(destFile.absolutePath)!!

                contentResolver.delete(
                    collection,
                    "${MediaStore.MediaColumns.DATA} = ?",
                    arrayOf(destFile.absolutePath)
                )

                val values = ContentValues().apply {
                    @Suppress("DEPRECATION")
                    put(MediaStore.MediaColumns.DATA, destFile.absolutePath)
                    put(MediaStore.MediaColumns.TITLE, title)
                    put(MediaStore.MediaColumns.MIME_TYPE, "audio/mpeg")
                    put(MediaStore.MediaColumns.SIZE, destFile.length())
                    put(MediaStore.Audio.Media.IS_RINGTONE,     if (isRingtone)     1 else 0)
                    put(MediaStore.Audio.Media.IS_NOTIFICATION, if (isNotification) 1 else 0)
                    put(MediaStore.Audio.Media.IS_ALARM,        if (isAlarm)        1 else 0)
                    put(MediaStore.Audio.Media.IS_MUSIC, 0)
                }

                soundUri = contentResolver.insert(collection, values)
                    ?: run { println("❌ MediaStore insert failed (legacy)"); return false }
            }

            // Set as default with retry logic for better compatibility
            try {
                RingtoneManager.setActualDefaultRingtoneUri(this, type, soundUri)
            } catch (e: SecurityException) {
                println("⚠️ SecurityException, retrying with permission check...")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.System.canWrite(this)) {
                    startActivity(Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS).setData(Uri.parse("package:$packageName")))
                    return false
                }
                throw e
            }

            println("✅ System sound set: $title (type=$type, path=$relativePath, uri=$soundUri)")
            true
        } catch (e: Exception) {
            println("❌ setSystemSound error: ${e.message}")
            e.printStackTrace()
            false
        }
    }

    /**
     * Enables the Sivoham app notification sound: persists the choice and
     * makes sure the SKS channel exists with the Sivoham sound. Uses the bundled
     * raw resource (stable URI) so a restored channel never points at a
     * deleted MediaStore entry.
     */
    private fun setAppNotificationSound(filePath: String, title: String): Boolean {
        return try {
            getSharedPreferences(SOUND_PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_APP_SOUND_ENABLED, true).apply()
            applyAppSoundChannel()
            println("✅ App notification sound set: $title")
            true
        } catch (e: Exception) {
            println("❌ setAppNotificationSound error: ${e.message}")
            e.printStackTrace()
            false
        }
    }
    // ── Wallpaper ──────────────────────────────────────────────────────────────

    /**
     * Sets the wallpaper on the screen(s) selected by [target]:
     * "home" → FLAG_SYSTEM, "lock" → FLAG_LOCK, "both" → both flags.
     *
     * Defaults to "home" so the lock screen wallpaper (used by WhatsApp and
     * other apps) is only changed when the user explicitly asks for it.
     *
     * The image is scaled to fit the screen without stretching (FIT_CENTER):
     * letterbox/pillarbox bars are black if the aspect ratio doesn't match.
     */
    private fun setWallpaper(filePath: String, target: String = "home"): Boolean {
        return try {
            val file = File(filePath)
            if (!file.exists()) { println("❌ Wallpaper file not found: $filePath"); return false }

            val originalBitmap = BitmapFactory.decodeFile(file.absolutePath)
                ?: run { println("❌ Failed to decode wallpaper"); return false }

            val wallpaperManager = WallpaperManager.getInstance(applicationContext)
            val dm = resources.displayMetrics
            val targetW = dm.widthPixels
            val targetH = dm.heightPixels

            println("📱 Screen: ${targetW}×${targetH}")
            println("🖼️  Original: ${originalBitmap.width}×${originalBitmap.height}")

            // FIT_CENTER: scale to fit within screen, preserve aspect ratio, center it
            val imageAspect = originalBitmap.width.toFloat() / originalBitmap.height.toFloat()
            val screenAspect = targetW.toFloat() / targetH.toFloat()

            val scaledW: Int
            val scaledH: Int
            if (imageAspect > screenAspect) {
                scaledW = targetW
                scaledH = (targetW / imageAspect).toInt()
            } else {
                scaledH = targetH
                scaledW = (targetH * imageAspect).toInt()
            }

            val scaled = android.graphics.Bitmap.createScaledBitmap(originalBitmap, scaledW, scaledH, true)

            // Create canvas with screen size, black background, image centered
            val canvasBmp = android.graphics.Bitmap.createBitmap(targetW, targetH, android.graphics.Bitmap.Config.ARGB_8888)
            val canvas = android.graphics.Canvas(canvasBmp)
            canvas.drawColor(android.graphics.Color.BLACK)
            val left = (targetW - scaledW) / 2f
            val top  = (targetH - scaledH) / 2f
            canvas.drawBitmap(scaled, left, top, null)

            println("✨ Scaled: ${scaledW}×${scaledH}, centered at (${left.toInt()},${top.toInt()})")

            val success: Boolean
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                val screenRect = android.graphics.Rect(0, 0, targetW, targetH)
                val flags = when (target) {
                    "lock" -> WallpaperManager.FLAG_LOCK
                    "both" -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
                    else   -> WallpaperManager.FLAG_SYSTEM
                }
                val id = wallpaperManager.setBitmap(canvasBmp, screenRect, true, flags)
                success = id != 0
                if (success) println("✅ Wallpaper set (target=$target, id=$id)")
                else println("❌ setBitmap returned 0 (target=$target) — wallpaper not applied")
            } else {
                // Pre-N: setBitmap always sets both home and lock
                wallpaperManager.setBitmap(canvasBmp)
                println("✅ Wallpaper set (legacy, pre-Android 7)")
                success = true
            }

            if (scaled != originalBitmap) originalBitmap.recycle()
            scaled.recycle()
            canvasBmp.recycle()

            success
        } catch (e: Exception) {
            println("❌ setWallpaper error: ${e.message}")
            e.printStackTrace()
            false
        }
    }

    // ── Settings / secure mode ─────────────────────────────────────────────────

    /**
     * Returns true if the current system sound for [type] contains "Sivoham" in its title/URI.
     */
    private fun isSivohamSet(type: Int): Boolean {
        return try {
            val uri = RingtoneManager.getActualDefaultRingtoneUri(this, type) ?: return false
            // Check URI string first (works for some devices)
            val uriStr = uri.toString().lowercase()
            if (uriStr.contains("sivoham")) return true
            // Check the title via RingtoneManager (more reliable)
            val ringtone = RingtoneManager.getRingtone(this, uri)
            val title = ringtone?.getTitle(this)?.lowercase() ?: ""
            if (title.contains("sivoham")) return true
            // Also query MediaStore by URI to get the title
            try {
                val cursor = contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.TITLE), null, null, null)
                cursor?.use {
                    if (it.moveToFirst()) {
                        val mediaTitle = it.getString(0)?.lowercase() ?: ""
                        if (mediaTitle.contains("sivoham")) return true
                    }
                }
            } catch (ignored: Exception) {}
            false
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Returns true if the user has enabled the Sivoham app notification sound.
     * Defaults to false when nothing has been stored.
     */
    private fun isSivohamAppNotificationSet(): Boolean = isAppSoundEnabled()
    /**
     * Resets a system sound type back to the Android default.
     */
    private fun resetSystemSound(type: Int): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.System.canWrite(this)) {
                startActivity(Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS).setData(Uri.parse("package:$packageName")))
                return false
            }
            // Setting null resets to the system default
            RingtoneManager.setActualDefaultRingtoneUri(this, type, null)
            println("✅ System sound reset to default (type=$type)")
            true
        } catch (e: Exception) {
            println("❌ resetSystemSound error: ${e.message}")
            false
        }
    }

    /**
     * Disables the Sivoham app notification sound: persists OFF and removes
     * the custom-sound channel so notifications use the system default sound.
     */
    private fun resetAppNotificationSound(): Boolean {
        return try {
            getSharedPreferences(SOUND_PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_APP_SOUND_ENABLED, false).apply()
            applyAppSoundChannel()
            println("✅ App notification sound reset to system default")
            true
        } catch (e: Exception) {
            println("❌ resetAppNotificationSound error: ${e.message}")
            false
        }
    }
    private fun openSystemSettings() {
        try {
            startActivity(
                Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS)
                    .setData(Uri.parse("package:$packageName"))
            )
        } catch (e: Exception) { println("❌ openSystemSettings: ${e.message}") }
    }

    private fun enableSecureMode() {
        if (!isSecureMode) {
            window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
            isSecureMode = true
        }
    }

    private fun disableSecureMode() {
        if (isSecureMode) {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            isSecureMode = false
        }
    }
}
